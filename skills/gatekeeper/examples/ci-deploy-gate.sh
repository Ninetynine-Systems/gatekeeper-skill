#!/usr/bin/env bash
# CI/CD deploy gate: require a human approval before shipping to production.
#
# Drop this in a pipeline step. The agent opens a Proposal, attaches the deploy
# plan as evidence, and blocks on the human's Decision. On exit 0 it runs the
# deploy; any other code exits non-zero so the pipeline fails closed.
#
# Requires: gk on PATH, GATEKEEPER_URL + GATEKEEPER_TOKEN set (see ../setup.md).
set -euo pipefail

VER="${VER:-$(git rev-parse --short HEAD)}"
CHANNEL="${GATEKEEPER_CHANNEL:-deploys}"
PLAN="${PLAN:-plan.md}"

# Build the propose command, attaching the plan only if it exists.
set -- gk propose "Deploy ${VER} to prod" "Ship ${VER} to production" \
  --consequence "On approval, the agent deploys ${VER} to the prod environment" \
  --channel "${CHANNEL}" \
  --var "version=${VER}" \
  --wait --json
if [ -f "${PLAN}" ]; then
  set -- "$@" --attach "${PLAN}"
fi

# Run the propose, capture its Decision exit code, then branch.
"$@" && status=0 || status=$?

case "${status}" in
  0)
    echo "approved → deploying ${VER} to prod"
    # Replace with the real deploy command for your pipeline:
    ./deploy.sh "${VER}"
    ;;
  10)
    echo "rejected → not deploying ${VER}" >&2
    exit 10
    ;;
  11)
    echo "timed out → no human approved in time; not deploying" >&2
    exit 11
    ;;
  13)
    echo "needs info → answer with 'gk comment <id>', then re-run" >&2
    exit 13
    ;;
  3)
    echo "auth error → check GATEKEEPER_TOKEN / GATEKEEPER_URL" >&2
    exit 3
    ;;
  4)
    echo "network error → Gatekeeper unreachable; failing closed" >&2
    exit 4
    ;;
  *)
    echo "unexpected exit (${status}) → failing the pipeline" >&2
    exit "${status}"
    ;;
esac
