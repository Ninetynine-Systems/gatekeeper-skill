#!/usr/bin/env bash
# Gate an irreversible action behind a human approval.
#
# Pattern: wrap a destructive command (here: `git push --force`) in a Gatekeeper
# Proposal. The agent blocks on the human's Decision and proceeds ONLY on exit 0.
# Every other exit code is handled — stop, retry, or surface — never ignored.
#
# Requires: gk on PATH, GATEKEEPER_URL + GATEKEEPER_TOKEN set (see ../setup.md).
set -euo pipefail

# What we want to do, only if a human approves.
BRANCH="${1:-main}"
CHANNEL="${GATEKEEPER_CHANNEL:-engineering}"

# `gk propose --wait` exits with the Decision code. Capture it, then branch.
gk propose "Force-push to ${BRANCH}" "Rewrite shared history on ${BRANCH}" \
  --consequence "On approval, the agent runs: git push --force origin ${BRANCH}" \
  --channel "${CHANNEL}" \
  --wait --json && status=0 || status=$?

case "${status}" in
  0)
    echo "approved → proceeding with force-push"
    git push --force origin "${BRANCH}"
    ;;
  10)
    echo "rejected → not force-pushing" >&2
    exit 10
    ;;
  11)
    echo "timed out → no human answered; not force-pushing" >&2
    exit 11
    ;;
  13)
    echo "needs info → answer with 'gk comment <id>', then re-propose" >&2
    exit 13
    ;;
  3)
    echo "auth error → check GATEKEEPER_TOKEN / GATEKEEPER_URL" >&2
    exit 3
    ;;
  4)
    echo "network error → server unreachable; safe to retry" >&2
    exit 4
    ;;
  *)
    echo "unexpected exit (${status}) → stopping and surfacing" >&2
    exit "${status}"
    ;;
esac
