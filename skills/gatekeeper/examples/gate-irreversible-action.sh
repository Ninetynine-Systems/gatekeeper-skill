#!/usr/bin/env bash
# Gate an irreversible action: force-push only after a human approves.
# Needs gk and the GATEKEEPER_* variables (see ../setup.md).
set -euo pipefail

BRANCH="${1:-main}"

gk ask \
  --title "Force-push to ${BRANCH}" \
  --context "Rewrites shared history on ${BRANCH}." \
  --consequence "On approval, the agent runs: git push --force-with-lease origin ${BRANCH}" \
  --channel "${GATEKEEPER_CHANNEL:-general}" \
  --wait --timeout 30m --json && status=0 || status=$?

case "${status}" in
  0)  git push --force-with-lease origin "${BRANCH}" ;;
  10) echo "rejected: not force-pushing" >&2; exit 10 ;;
  11) echo "expired: no human answered; not force-pushing" >&2; exit 11 ;;
  13) echo "needs info: run gk reply, then gk wait" >&2; exit 13 ;;
  14) echo "still open: run gk wait to keep waiting" >&2; exit 14 ;;
  *)  echo "exit ${status}: not force-pushing" >&2; exit "${status}" ;;
esac
