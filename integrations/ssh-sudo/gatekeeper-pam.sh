#!/usr/bin/env bash
# Gatekeeper SSH / sudo approval gate for pam_exec.so.
#
# Place in the PAM *account* stack so it fires for every auth method, including
# publickey (the auth stack is skipped for key-based SSH). Exit 0 grants access
# (PAM_SUCCESS); any non-zero denies it. Config is sourced from the file named by
# the first argument (default /etc/gatekeeper/pam-gate.env), which wins over the
# environment. See README.md for the install recipe and the lockout / fail-open
# notes. Set GK_BIN to point at gk (used by tests).
set -uo pipefail

CONFIG_FILE="${1:-/etc/gatekeeper/pam-gate.env}"

# log <syslog-level> <message...> -> stderr always, syslog when available.
log() {
  local level="$1"; shift
  echo "gatekeeper-pam: $*" >&2
  if command -v logger >/dev/null 2>&1; then
    logger -p "authpriv.${level}" -t gatekeeper-pam -- "$*" 2>/dev/null || true
  fi
}

# csv_contains <csv> <value> -> 0 if value is a trimmed member of the CSV list.
csv_contains() {
  local csv="$1" needle="$2" item
  local IFS=','
  for item in $csv; do
    item="${item#"${item%%[![:space:]]*}"}"   # ltrim
    item="${item%"${item##*[![:space:]]}"}"    # rtrim
    [ "$item" = "$needle" ] && return 0
  done
  return 1
}

# gate_decision <user> <rhost> -> echoes one of:
#   gate | skip:user | skip:allowlist | skip:console
# Pure: reads only its args and GATEKEEPER_{SKIP,GATE}_USERS, REQUIRE_RHOST.
gate_decision() {
  local user="$1" rhost="$2"
  if [ -n "${GATEKEEPER_SKIP_USERS:-}" ] && csv_contains "${GATEKEEPER_SKIP_USERS}" "$user"; then
    echo "skip:user"; return 0
  fi
  if [ -n "${GATEKEEPER_GATE_USERS:-}" ] && ! csv_contains "${GATEKEEPER_GATE_USERS}" "$user"; then
    echo "skip:allowlist"; return 0
  fi
  if [ "${GATEKEEPER_REQUIRE_RHOST:-1}" = "1" ] && [ -z "$rhost" ]; then
    echo "skip:console"; return 0
  fi
  echo "gate"
}

# resolve_gk -> path to a runnable gk on stdout, or non-zero if not found.
# Unlike the GitHub Action, the gate never downloads during a login handshake;
# gk must be installed on the host (see README).
resolve_gk() {
  if [ -n "${GK_BIN:-}" ]; then printf '%s' "$GK_BIN"; return 0; fi
  if command -v gk >/dev/null 2>&1; then command -v gk; return 0; fi
  [ -x /usr/local/bin/gk ] && { printf '%s' /usr/local/bin/gk; return 0; }
  return 1
}

# fail_or_allow <syslog-level> <message...> -> exit per GATEKEEPER_FAIL_OPEN.
# Used for Gatekeeper-side errors (server down, auth/config, gk missing).
fail_or_allow() {
  local level="$1"; shift
  if [ "${GATEKEEPER_FAIL_OPEN:-0}" = "1" ]; then
    log "$level" "$* — FAIL_OPEN set, allowing"
    exit 0
  fi
  log "$level" "$* — denying"
  exit 1
}

main() {
  if [ -r "$CONFIG_FILE" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG_FILE"
  elif [ -z "${GATEKEEPER_URL:-}" ]; then
    # Never go on with the defaults: they let local sessions, so every sudo,
    # through without an ask.
    log err "cannot read $CONFIG_FILE (the sudo PAM line needs \`seteuid\`) — denying"
    exit 1
  fi

  local user="${PAM_USER:-unknown}" rhost="${PAM_RHOST:-}"
  local service="${PAM_SERVICE:-ssh}" tty="${PAM_TTY:-}"
  local host; host="$(hostname 2>/dev/null || echo localhost)"

  local decision; decision="$(gate_decision "$user" "$rhost")"
  if [ "$decision" != "gate" ]; then
    log notice "allow ungated ($decision) user=$user rhost=${rhost:-console} service=$service"
    exit 0
  fi

  if [ -z "${GATEKEEPER_URL:-}" ] || [ -z "${GATEKEEPER_TOKEN:-}" ] || [ -z "${GATEKEEPER_WORKSPACE:-}" ]; then
    log err "GATEKEEPER_URL/GATEKEEPER_TOKEN/GATEKEEPER_WORKSPACE not configured for user=$user — denying"
    exit 1
  fi

  local gk
  gk="$(resolve_gk)" || fail_or_allow err "gk binary not found (install it or set GK_BIN)"

  local title context
  if [ "$service" = "sudo" ]; then
    title="sudo by $user on $host"
  else
    title="SSH access: $user@$host from ${rhost:-local}"
  fi
  context="${service} access requested for \`${user}\` on \`${host}\` from \`${rhost:-local console}\`${tty:+ (tty \`${tty}\`)}.

- **PAM service:** \`${service}\`
- **PAM user:** \`${user}\`
- **Remote host:** \`${rhost:-local}\`
- **Host:** \`${host}\`"

  # No --idempotency-key: gk then uses a fresh one, so every login is a new ask.
  # A key built from the PID repeats after a reboot or when the PID is reused, and
  # the server would answer with the old, already approved ask.
  local args=(
    ask
    --title "$title"
    --context "$context"
    --consequence "Grants $service access to $user on $host."
    --channel "${GATEKEEPER_CHANNEL:-access}"
    --wait
    --timeout "${GATEKEEPER_WAIT:-60s}"
    --json
  )

  # Capture gk stdout so JSON is never echoed into the login session (tokens/PII).
  local out code
  out="$(GATEKEEPER_URL="$GATEKEEPER_URL" \
    GATEKEEPER_TOKEN="$GATEKEEPER_TOKEN" \
    GATEKEEPER_WORKSPACE="$GATEKEEPER_WORKSPACE" \
    "$gk" "${args[@]}" 2>/dev/null)"
  code=$?

  case "$code" in
    0)
      log notice "GRANT user=$user rhost=${rhost:-console} service=$service"
      exit 0
      ;;
    10) log notice "DENY (rejected) user=$user service=$service"; exit 1 ;;
    11) log notice "DENY (expired) user=$user service=$service"; exit 1 ;;
    12) log notice "DENY (cancelled) user=$user service=$service"; exit 1 ;;
    13) log notice "DENY (needs info) user=$user service=$service"; exit 1 ;;
    14) log notice "DENY (pending timeout) user=$user service=$service"; exit 1 ;;
    1)  fail_or_allow err "gk transport/auth error (exit 1) user=$user" ;;
    2)  fail_or_allow err "gk usage/config error (exit 2) user=$user" ;;
    *)  fail_or_allow err "gk failed (exit $code) user=$user" ;;
  esac
}

# Only run when executed, not when sourced (tests source for unit checks).
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi
