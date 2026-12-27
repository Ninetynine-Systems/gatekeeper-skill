#!/usr/bin/env bash
# Gatekeeper approval gate. Inputs arrive as INPUT_* env vars from action.yml;
# GitHub provides GITHUB_* + GITHUB_OUTPUT + GITHUB_STEP_SUMMARY. Set GK_BIN to
# use an existing gk and skip the download (used by tests).
set -euo pipefail

die() { echo "gatekeeper-approve: $1" >&2; exit 1; }

# resolve_target <uname-s> <uname-m> -> Go release asset suffix (<goos>-<goarch>) on stdout.
resolve_target() {
  local os arch
  case "$1" in
    Linux) os="linux" ;;
    Darwin) os="darwin" ;;
    *) die "unsupported OS: $1" ;;
  esac
  case "$2" in
    x86_64|amd64) arch="amd64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) die "unsupported architecture: $2" ;;
  esac
  printf '%s-%s' "$os" "$arch"
}

# resolve_gk -> path to a runnable gk on stdout (download + verify if no GK_BIN).
resolve_gk() {
  if [ -n "${GK_BIN:-}" ]; then printf '%s' "$GK_BIN"; return; fi
  local target base tmp want got
  target="$(resolve_target "$(uname -s)" "$(uname -m)")" || exit 1
  base="${GK_RELEASE_BASE:-https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/download/${INPUT_GK_VERSION}}"
  tmp="$(mktemp -d)"
  curl -fsSL "${base}/gk-${target}" -o "${tmp}/gk" || die "failed to download gk-${target}"
  curl -fsSL "${base}/SHA256SUMS" -o "${tmp}/SHA256SUMS" || die "failed to download SHA256SUMS"
  want="$(grep " gk-${target}\$" "${tmp}/SHA256SUMS" | awk '{print $1}')" || true
  [ -n "$want" ] || die "no checksum entry for gk-${target}"
  if command -v sha256sum >/dev/null 2>&1; then
    got="$(sha256sum "${tmp}/gk" | awk '{print $1}')"
  else
    got="$(shasum -a 256 "${tmp}/gk" | awk '{print $1}')"
  fi
  [ "$want" = "$got" ] || die "gk checksum mismatch for gk-${target}"
  chmod +x "${tmp}/gk"
  printf '%s' "${tmp}/gk"
}

main() {
  : "${INPUT_SERVER_URL:?server-url is required}"
  : "${INPUT_WORKSPACE:?workspace is required}"
  : "${INPUT_API_KEY:?api-key is required}"
  : "${INPUT_TITLE:?title is required}"
  : "${INPUT_SUMMARY:?summary is required}"

  local gk workspace channel run_url context_md
  gk="$(resolve_gk)" || exit 1
  workspace="$INPUT_WORKSPACE"
  channel="${INPUT_CHANNEL:-general}"
  run_url="${GITHUB_SERVER_URL:-https://github.com}/${GITHUB_REPOSITORY:-}/actions/runs/${GITHUB_RUN_ID:-}"

  context_md="${INPUT_SUMMARY}"
  if [ -n "${GITHUB_REPOSITORY:-}" ]; then
    context_md="${context_md}"$'\n\n'"---"$'\n'"- Repository: \`${GITHUB_REPOSITORY}\`"
    [ -n "${GITHUB_REF:-}" ] && context_md="${context_md}"$'\n'"- Ref: \`${GITHUB_REF}\`"
    [ -n "${GITHUB_SHA:-}" ] && context_md="${context_md}"$'\n'"- Commit: \`${GITHUB_SHA}\`"
    [ -n "${GITHUB_ACTOR:-}" ] && context_md="${context_md}"$'\n'"- Actor: \`${GITHUB_ACTOR}\`"
    [ -n "${GITHUB_WORKFLOW:-}" ] && context_md="${context_md}"$'\n'"- Workflow: ${GITHUB_WORKFLOW}"
    [ -n "${GITHUB_RUN_ID:-}" ] && context_md="${context_md}"$'\n'"- Run: ${run_url}"
  fi

  local args=(
    ask
    --title "$INPUT_TITLE"
    --context "$context_md"
    --channel "$channel"
    --wait
    --timeout "${INPUT_TIMEOUT:-1h}"
    --idempotency-key "${INPUT_IDEMPOTENCY_KEY:-${GITHUB_RUN_ID:-}}"
    --json
  )
  [ -n "${INPUT_CONSEQUENCE:-}" ] && args+=(--consequence "$INPUT_CONSEQUENCE")

  local output code
  set +e
  output="$(
    GATEKEEPER_URL="$INPUT_SERVER_URL" \
    GATEKEEPER_WORKSPACE="$workspace" \
    GATEKEEPER_TOKEN="$INPUT_API_KEY" \
    "$gk" "${args[@]}"
  )"
  code=$?
  set -e

  local id url status result msg
  id="$(printf '%s' "$output" | grep -oE '"id"[[:space:]]*:[[:space:]]*"[0-9]+"' | grep -oE '[0-9]+' | head -1 || true)"
  url="${INPUT_SERVER_URL%/}/w/${workspace}/c/${channel}/${id}"

  case "$code" in
    0)  status="approved";   result=0; msg="Approved" ;;
    10) status="rejected";   result=1; msg="Ask was rejected" ;;
    11) status="expired";    result=1; msg="Expired waiting for approval" ;;
    12) status="cancelled";  result=1; msg="Ask was cancelled" ;;
    13) status="needs_info"; result=1; msg="Approver requested more information" ;;
    14) status="open";       result=1; msg="Still open at the wait deadline" ;;
    2)  status="error";      result=1; msg="Invalid gk invocation arguments" ;;
    *)  status="error";      result=1; msg="gk failed (exit ${code})" ;;
  esac

  {
    echo "ask-id=${id}"
    echo "ask-url=${url}"
    echo "status=${status}"
  } >> "${GITHUB_OUTPUT:-/dev/stdout}"

  {
    echo "### Gatekeeper approval gate"
    echo ""
    echo "- Ask: [${id:-unknown}](${url})"
    echo "- Outcome: **${msg}**"
  } >> "${GITHUB_STEP_SUMMARY:-/dev/stdout}"

  [ "$result" -eq 0 ] || echo "::error::${msg}"
  exit "$result"
}

# Only run main when executed, not when sourced (the test sources for unit checks).
if [ "${BASH_SOURCE[0]}" = "${0}" ]; then
  main "$@"
fi
