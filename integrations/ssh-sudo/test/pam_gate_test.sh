#!/usr/bin/env bash
# Tests gatekeeper-pam.sh without a real gk, PAM, network, or root. Pure helpers
# are unit-tested by sourcing the script in a subshell; the whole gate is run
# against a stub gk (via GK_BIN) that records whether it was called and returns
# a chosen exit code. We assert the gate's exit status and its log output.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
gate_sh="${here}/../gatekeeper-pam.sh"
fails=0

check() { # actual expected label
  if [ "$1" = "$2" ]; then
    echo "ok: $3"
  else
    echo "FAIL: $3 (got '$1', want '$2')"
    fails=$((fails + 1))
  fi
}

# --- Unit: csv_contains (sourced in subshells to isolate env) ---
src='source "'"$gate_sh"'";'
check "$( (eval "$src"; csv_contains "a,b,c" b && echo yes || echo no) )" "yes" "csv_contains member"
check "$( (eval "$src"; csv_contains "a,b,c" x && echo yes || echo no) )" "no" "csv_contains non-member"
check "$( (eval "$src"; csv_contains "root, alice , bob" alice && echo yes || echo no) )" "yes" "csv_contains trims spaces"
check "$( (eval "$src"; csv_contains "" alice && echo yes || echo no) )" "no" "csv_contains empty csv"

# --- Unit: gate_decision ---
check "$( (eval "$src"; GATEKEEPER_SKIP_USERS=root gate_decision root 1.2.3.4) )" \
  "skip:user" "skip-list bypasses"
check "$( (eval "$src"; GATEKEEPER_GATE_USERS=alice gate_decision bob 1.2.3.4) )" \
  "skip:allowlist" "allowlist excludes others"
check "$( (eval "$src"; GATEKEEPER_GATE_USERS=alice gate_decision alice 1.2.3.4) )" \
  "gate" "allowlist includes member"
check "$( (eval "$src"; GATEKEEPER_REQUIRE_RHOST=1 gate_decision alice "") )" \
  "skip:console" "local console bypasses by default"
check "$( (eval "$src"; GATEKEEPER_REQUIRE_RHOST=0 gate_decision alice "") )" \
  "gate" "console gated when REQUIRE_RHOST=0"
check "$( (eval "$src"; gate_decision alice 1.2.3.4) )" \
  "gate" "remote login gated by default"

# --- Integration: stub gk, run the whole gate per exit code ---
RC=""; ERRLOG=""; CALLED=""; ARGS=""
run_case() { # exit_code [extra env assignments...]
  local exit_code="$1"; shift
  local tmp; tmp="$(mktemp -d)"
  cat > "${tmp}/gk" <<EOF
#!/bin/sh
touch "${tmp}/called"
printf '%s\n' "\$@" > "${tmp}/args"
echo '{"id":"7","status":"approved"}'
exit ${exit_code}
EOF
  chmod +x "${tmp}/gk"
  # shellcheck disable=SC2086
  env GK_BIN="${tmp}/gk" \
    GATEKEEPER_URL="https://gk.example" GATEKEEPER_TOKEN="k" \
    GATEKEEPER_WORKSPACE="ops" \
    GATEKEEPER_WAIT="1s" \
    PAM_USER="alice" PAM_RHOST="1.2.3.4" PAM_SERVICE="sshd" PAM_TTY="ssh" \
    "$@" \
    bash "$gate_sh" 2>"${tmp}/err"
  RC=$?
  ERRLOG="$(cat "${tmp}/err")"
  CALLED="no"; [ -f "${tmp}/called" ] && CALLED="yes"
  ARGS=""; [ -f "${tmp}/args" ] && ARGS="$(cat "${tmp}/args")"
}

run_case 0
check "$RC" "0" "approved -> grant (exit 0)"
check "$CALLED" "yes" "approved -> gk was called"
check "$(printf '%s\n' "$ARGS" | head -n 1)" "ask" "invokes Go gk ask subcommand"
check "$(printf '%s\n' "$ARGS" | grep -c '^--title$')" "1" "passes --title"
check "$(printf '%s\n' "$ARGS" | grep -c '^--context$')" "1" "passes --context"
check "$(printf '%s\n' "$ARGS" | grep -c '^--wait$')" "1" "passes --wait"
check "$(printf '%s\n' "$ARGS" | grep -c '^--timeout$')" "1" "passes --timeout"
check "$(printf '%s\n' "$ARGS" | grep -c '^--idempotency-key$')" "0" "every login is a new ask"
check "$(printf '%s' "$ERRLOG" | grep -ci 'grant')" "1" "approved -> logs GRANT"

run_case 10
check "$RC" "1" "rejected -> deny (exit 1)"
check "$(printf '%s' "$ERRLOG" | grep -ci 'deny')" "1" "rejected -> logs DENY"

run_case 11
check "$RC" "1" "expired -> deny (exit 1)"

run_case 12
check "$RC" "1" "cancelled -> deny (exit 1)"

run_case 13
check "$RC" "1" "needs_info -> deny (exit 1)"

run_case 14
check "$RC" "1" "pending -> deny (exit 1)"

run_case 1
check "$RC" "1" "gk error (exit 1) + fail-closed -> deny (exit 1)"

run_case 1 GATEKEEPER_FAIL_OPEN=1
check "$RC" "0" "gk error (exit 1) + FAIL_OPEN -> allow (exit 0)"
check "$(printf '%s' "$ERRLOG" | grep -ci 'allow')" "1" "fail-open -> logs allow"

run_case 2 GATEKEEPER_FAIL_OPEN=1
check "$RC" "0" "gk usage error (exit 2) + FAIL_OPEN -> allow (exit 0)"

# Skip path must NOT call gk (local console bypass).
run_case 0 PAM_RHOST=""
check "$RC" "0" "console login -> allow ungated (exit 0)"
check "$CALLED" "no" "console login -> gk NOT called"

# Skip-user path must NOT call gk even for a remote login.
run_case 0 GATEKEEPER_SKIP_USERS=alice
check "$RC" "0" "skip-user -> allow ungated (exit 0)"
check "$CALLED" "no" "skip-user -> gk NOT called"

# Missing config -> deny (fail closed on misconfiguration).
tmp="$(mktemp -d)"
env -i PATH="$PATH" PAM_USER="alice" PAM_RHOST="1.2.3.4" PAM_SERVICE="sshd" \
  bash "$gate_sh" /nonexistent-config 2>"${tmp}/err"
check "$?" "1" "missing URL/token/workspace -> deny (exit 1)"
check "$(grep -ci 'denying' "${tmp}/err")" "1" "missing config -> logs denying"

# An unreadable config must not fall back to defaults, which skip local sessions:
# that let sudo through without an ask.
env -i PATH="$PATH" PAM_USER="alice" PAM_SERVICE="sudo" \
  bash "$gate_sh" /nonexistent-config 2>"${tmp}/err"
check "$?" "1" "sudo without a readable config -> deny (exit 1)"
check "$(grep -c '^account.* seteuid ' "${here}/../examples/sudo")" "1" "the sudo example runs the gate as root"

# Missing workspace -> deny (fail closed on misconfiguration).
tmp2="$(mktemp -d)"
env -i PATH="$PATH" GATEKEEPER_URL="https://gk.example" GATEKEEPER_TOKEN="k" \
  PAM_USER="alice" PAM_RHOST="1.2.3.4" PAM_SERVICE="sshd" \
  bash "$gate_sh" /nonexistent-config 2>"${tmp2}/err"
check "$?" "1" "missing GATEKEEPER_WORKSPACE -> deny (exit 1)"
check "$(grep -ci 'GATEKEEPER_WORKSPACE' "${tmp2}/err")" "1" "missing workspace -> logs GATEKEEPER_WORKSPACE"

if [ "$fails" -ne 0 ]; then echo "${fails} checks failed"; exit 1; fi
echo "all checks passed"
