#!/usr/bin/env bash
# Tests run.sh without network or a real gk: a stub gk on PATH (via GK_BIN)
# captures arguments/env, returns a fixed JSON and chosen exit code; we assert
# run.sh's exit status, CLI invocation, $GITHUB_OUTPUT, and $GITHUB_STEP_SUMMARY.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
run_sh="${here}/../run.sh"
fails=0

check() { # actual expected label
  if [ "$1" = "$2" ]; then
    echo "ok: $3"
  else
    echo "FAIL: $3 (got '$1', want '$2')"
    fails=$((fails + 1))
  fi
}

# --- Unit: resolve_target (pure; sourced in a subshell to isolate set -e) ---
check "$( (source "$run_sh"; resolve_target Linux x86_64) )" \
  "linux-amd64" "resolve_target linux amd64"
check "$( (source "$run_sh"; resolve_target Linux aarch64) )" \
  "linux-arm64" "resolve_target linux arm64"
check "$( (source "$run_sh"; resolve_target Darwin arm64) )" \
  "darwin-arm64" "resolve_target darwin arm64"

# --- Unit: resolve_gk downloads and verifies (file:// release, no network) ---
rel="$(mktemp -d)"
asset="gk-$( (source "$run_sh"; resolve_target "$(uname -s)" "$(uname -m)") )"
echo "release build" > "${rel}/${asset}"
( cd "$rel" && { sha256sum "$asset" 2>/dev/null || shasum -a 256 "$asset"; } > SHA256SUMS )
got_gk="$( (source "$run_sh"; GK_RELEASE_BASE="file://${rel}" resolve_gk) )"
check "$(cat "$got_gk" 2>/dev/null)" "release build" "resolve_gk returns the verified download"
echo "tampered" > "${rel}/${asset}"
(source "$run_sh"; GK_RELEASE_BASE="file://${rel}" resolve_gk) >/dev/null 2>&1
check "$?" "1" "resolve_gk rejects a checksum mismatch"

# --- Integration: stub gk, run the whole script per exit code ---
RC=""; OUT=""; SUM=""; CAPTURED_ARGS=""; CAPTURED_WS=""
run_case() {
  local exit_code="$1" tmp
  tmp="$(mktemp -d)"
  cat > "${tmp}/gk" <<EOF
#!/bin/sh
printf '%s\n' "\$*" > "${tmp}/args"
printf '%s' "\${GATEKEEPER_WORKSPACE:-}" > "${tmp}/ws"
echo '{"id":"4242","status":"approved"}'
exit ${exit_code}
EOF
  chmod +x "${tmp}/gk"
  GK_BIN="${tmp}/gk" \
  INPUT_SERVER_URL="https://gk.example" INPUT_WORKSPACE="acme" INPUT_API_KEY="k" \
  INPUT_TITLE="Deploy" INPUT_SUMMARY="ship it" INPUT_CHANNEL="deploys" \
  INPUT_TIMEOUT="1h" INPUT_GK_VERSION="gk-v1.0.0" \
  GITHUB_REPOSITORY="o/r" GITHUB_SHA="abc123" GITHUB_RUN_ID="99" \
  GITHUB_OUTPUT="${tmp}/out" GITHUB_STEP_SUMMARY="${tmp}/sum" \
  bash "$run_sh"
  RC=$?
  OUT="$(cat "${tmp}/out")"
  SUM="$(cat "${tmp}/sum")"
  CAPTURED_ARGS="$(cat "${tmp}/args")"
  CAPTURED_WS="$(cat "${tmp}/ws")"
}

run_case 0
check "$RC" "0" "approved → exit 0"
check "$CAPTURED_WS" "acme" "passes GATEKEEPER_WORKSPACE"
check "$(printf '%s' "$CAPTURED_ARGS" | grep -c '^ask --title Deploy ')" "1" "invokes gk ask --title"
check "$(printf '%s' "$CAPTURED_ARGS" | grep -c -- '--wait --timeout 1h')" "1" "invokes --wait --timeout"
check "$(printf '%s' "$OUT" | grep -c 'status=approved')" "1" "approved → status output"
check "$(printf '%s' "$OUT" | grep -c 'ask-id=4242')" "1" "approved → id output"
check "$(printf '%s' "$OUT" | grep -c 'ask-url=https://gk.example/w/acme/c/deploys/4242')" "1" "approved → canonical workspace url output"

run_case 10
check "$RC" "1" "rejected → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=rejected')" "1" "rejected → status output"
check "$(printf '%s' "$SUM" | grep -ci 'rejected')" "1" "rejected → summary text"

run_case 11
check "$RC" "1" "expired → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=expired')" "1" "expired → status output"

run_case 12
check "$RC" "1" "cancelled → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=cancelled')" "1" "cancelled → status output"

run_case 13
check "$RC" "1" "needs_info → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=needs_info')" "1" "needs_info → status output"

run_case 14
check "$RC" "1" "open (timed out waiting) → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=open')" "1" "open → status output"

run_case 1
check "$RC" "1" "error → exit 1"
check "$(printf '%s' "$OUT" | grep -c 'status=error')" "1" "error → status output"

# --- action.yml metadata contract (grep-based: no YAML lib dependency) ---
action_yml="${here}/../action.yml"
check "$(grep -c 'using: "composite"' "$action_yml")" "1" "action.yml is a composite action"
for key in ask-id ask-url status; do
  check "$(grep -cE "^  ${key}:" "$action_yml")" "1" "action.yml output: ${key}"
done
for key in server-url workspace api-key title summary; do
  check "$(grep -cE "^  ${key}:" "$action_yml")" "1" "action.yml input: ${key}"
done

if [ "$fails" -ne 0 ]; then echo "${fails} checks failed"; exit 1; fi
echo "all checks passed"
