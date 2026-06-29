#!/usr/bin/env bash
# Ask a human to choose among options (single-select Decision schema).
#
# Pattern: define a single-select schema inline and pipe it to
# `gk propose --decision-schema -`. The agent blocks, then reads the chosen
# option id from the Proposal's `--json` output.
#
# Outcome nuance (see ../decision-schemas.md): an option whose `effect` is
# `record` settles the Proposal as `resolved` (exit 15) — a choice that grants
# nothing. An option whose `effect` is `grant` settles it as `approved`
# (exit 0). Either way a human made a selection, so read the chosen option from
# the response `decided_options` array on BOTH 0 and 15. A `deny` option (or a
# rejecting policy) is exit 10.
#
# Field-name note: `--option` / `selected_option_ids` is what an APPROVER sends;
# the server RETURNS the chosen options to you in `decided_options` (an array of
# option objects, each with `id`, `label`, `effect`). Read `decided_options`.
#
# Requires: gk on PATH, GATEKEEPER_URL + GATEKEEPER_TOKEN set (see ../setup.md).
# jq is optional — a grep/sed fallback is used when jq is unavailable.
set -euo pipefail

CHANNEL="${GATEKEEPER_CHANNEL:-engineering}"

# Extract the first selected option id from the captured --json output.
read_choice() {
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$1" | jq -r '.decided_options[0].id // empty'
  else
    printf '%s' "$1" \
      | tr -d '[:space:]' \
      | grep -o '"decided_options":\[{"id":"[^"]*"' \
      | grep -o '"[^"]*"$' \
      | tr -d '"'
  fi
}

# A single-select schema: 2..=12 options, unique ids. Every choice here is a
# plain `record` — it tells the agent which strategy to use but grants nothing,
# so an approved selection settles the Proposal as `resolved` (exit 15).
out="$(
  gk propose "Which rollout strategy?" "Pick how to ship the new release" \
    --consequence "The agent rolls out using the strategy the human selects" \
    --channel "${CHANNEL}" \
    --decision-schema - \
    --wait --json <<'JSON'
{
  "selection_mode": "single",
  "options": [
    { "id": "canary",      "label": "Canary (5% then ramp)",  "effect": { "kind": "record" } },
    { "id": "blue_green",  "label": "Blue/green cutover",     "effect": { "kind": "record" } },
    { "id": "all_at_once", "label": "All at once",            "effect": { "kind": "record" } }
  ]
}
JSON
)" && status=0 || status=$?

case "${status}" in
  0 | 15)
    # Settled with a selection (15 = record/resolved, 0 = grant/approved).
    choice="$(read_choice "${out}")"
    if [ -z "${choice}" ]; then
      echo "settled but no option id found in JSON → stopping" >&2
      exit 1
    fi
    echo "human selected: ${choice}"
    ;;
  10)
    echo "rejected → no rollout" >&2
    exit 10
    ;;
  11)
    echo "timed out → no human answered" >&2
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
