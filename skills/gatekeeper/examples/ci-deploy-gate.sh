#!/usr/bin/env bash
# CI gate: deploy only after a human approves. Any other result fails the job.
# Needs gk and the GATEKEEPER_* variables (see ../setup.md).
set -euo pipefail

VER="${VER:-$(git rev-parse --short HEAD)}"
PLAN="${PLAN:-plan.md}"

args=(
  --title "Deploy ${VER} to production"
  --context "Promote build ${VER} from staging."
  --consequence "On approval, ${VER} goes live in production."
  --channel "${GATEKEEPER_CHANNEL:-general}"
  --idempotency-key "deploy-prod-${VER}" # a re-run finds the same ask
  --wait --timeout "${GATE_TIMEOUT:-1h}" --json
)
if [ -f "${PLAN}" ]; then
  args+=(--attach "${PLAN}")
fi

gk ask "${args[@]}" && status=0 || status=$?
if [ "${status}" -ne 0 ]; then
  echo "not approved (exit ${status}): not deploying ${VER}" >&2
  exit "${status}"
fi

./deploy.sh "${VER}" # replace with your deploy command
