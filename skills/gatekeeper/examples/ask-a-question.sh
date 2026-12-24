#!/usr/bin/env bash
# Ask a human to choose, then read the choice.
# Needs jq, gk and the GATEKEEPER_* variables (see ../setup.md).
#
# No option here has an effect, so any choice exits 0 ("answered"). The exit code
# alone does not say what to do: read the chosen id.
set -euo pipefail

out="$(gk ask \
  --title "Which rollout strategy for the new release?" \
  --context "Error rate on staging is normal." \
  --consequence "The agent rolls out with the strategy you choose." \
  --channel "${GATEKEEPER_CHANNEL:-general}" \
  --kind choose_one \
  --options "canary:Canary (5% first),blue_green:Blue/green,all:All at once,none:Do not roll out" \
  --wait --timeout 30m --json)" && status=0 || status=$?

if [ "${status}" -ne 0 ]; then
  echo "no answer (exit ${status}): not rolling out" >&2
  exit "${status}"
fi

choice="$(printf '%s' "${out}" | jq -r '.answers[-1].answers.q1.selected[0] // empty')"
case "${choice}" in
  canary | blue_green | all) echo "human chose: ${choice}" ;;
  none) echo "human chose not to roll out" ;;
  *) echo "no usable choice in the answer: stopping" >&2; exit 1 ;;
esac
