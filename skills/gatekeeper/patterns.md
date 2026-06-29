# Patterns

Fuller recipes for putting a human in the loop with the `gk` CLI. Each is a
runnable snippet that **branches on the exit code** and proceeds **only on exit
`0`**. The framing throughout: gate the irreversible parts, let the agent run
free on the reversible work.

Every command, flag, and exit code below comes from the `gk` contract. For the
exhaustive list see [command-reference.md](command-reference.md); for schema
detail see [decision-schemas.md](decision-schemas.md); for first-time auth and
bot identity see [setup.md](setup.md).

Exit codes used here (full table in [command-reference.md](command-reference.md)):

| Code | Meaning |
|----:|---------|
| 0 | approved → proceed |
| 3 | auth/config error (no token, 401/403) |
| 4 | network error (unreachable / 5xx) — safe to retry |
| 6 | conflict (409 — e.g. duplicate decision, not pending) |
| 10 | rejected → do NOT proceed |
| 11 | timed out → no human answered |
| 13 | needs info → answer, then re-wait |
| 14 | still pending at the `--wait` deadline |
| 15 | resolved — a schema `record` option settled it (granted nothing) |

---

## 1. Gate an irreversible action

**When to use:** a single consequential step that is hard or impossible to undo
— `git push --force` to a shared branch, a destructive migration, deleting
backups, rotating production credentials. You want one human to approve before
it runs.

A plain binary Proposal: block on the verdict, branch on the exit code, proceed
only on `0`.

```bash
gk propose "Force-push main to drop the leaked commit" \
  --summary "Rewrites shared history on main to remove a committed secret." \
  --consequence "main is force-pushed; everyone must reset their local main." \
  --channel infra \
  --attach diff.patch \
  --wait --json
case $? in
  0)  git push --force-with-lease origin main ;;          # approved → proceed
  10) echo "rejected → do NOT force-push" >&2; exit 1 ;;   # rejected
  11) echo "timed out → no human answered" >&2; exit 1 ;;  # timed out
  13) echo "needs info → answer in the thread, then re-wait" >&2; exit 1 ;;
  3)  echo "auth error → check GATEKEEPER_TOKEN" >&2; exit 1 ;;
  4)  echo "network error → retry later" >&2; exit 1 ;;
  *)  echo "unexpected ($?) → stop and surface" >&2; exit 1 ;;
esac
```

Notes:

- `--consequence` is what the human sees as "what happens if I approve" — make
  it concrete. It defaults to the summary, but a precise consequence is what
  earns a confident yes.
- `--attach <FILE>` (repeatable) puts the evidence (a diff, a query plan) in
  front of the approver.
- `--wait [DUR]` blocks up to `DUR` (default `15m`); without it, `gk propose`
  returns immediately and you must `gk wait <ID>` later.

Full runnable script: [examples/gate-irreversible-action.sh](examples/gate-irreversible-action.sh).

---

## 2. Decision among options

**When to use:** the human should pick **one** path, not just say yes/no — which
region to deploy to, which rollback target, which of several fixes to apply.
Model it as a **single-select** Decision schema; the approved option's id comes
back in the JSON.

```bash
gk propose "Pick the rollback target for the prod incident" \
  --summary "Service is degraded; choose how far back to roll prod." \
  --channel deploys \
  --decision-schema - --wait --json <<'JSON' >result.json
{
  "selection_mode": "single",
  "options": [
    { "id": "last_good", "label": "Roll back to last known-good release",
      "effect": { "kind": "grant", "scope_label": "rollback-last-good" } },
    { "id": "one_back", "label": "Roll back exactly one release",
      "effect": { "kind": "grant", "scope_label": "rollback-one-back" } },
    { "id": "hold", "label": "Hold — do not roll back",
      "effect": { "kind": "deny" } }
  ]
}
JSON
status=$?
case $status in
  0)
    # Approved with a chosen option. Read it from the response `decided_options`
    # array (each item is an option object: {id, label, effect, ...}).
    if command -v jq >/dev/null 2>&1; then
      choice=$(jq -r '.decided_options[0].id' result.json)
    else
      # Fallback without jq: grab the first id inside decided_options.
      choice=$(tr -d ' \n' <result.json \
        | sed -n 's/.*"decided_options":\[{"id":"\([a-z0-9_-]*\)".*/\1/p')
    fi
    case "$choice" in
      last_good) roll_back_to_last_good ;;
      one_back)  roll_back_one_release ;;
      *) echo "unknown option: $choice" >&2; exit 1 ;;
    esac
    ;;
  10) echo "rejected → hold position" >&2; exit 1 ;;
  11) echo "timed out → no human answered" >&2; exit 1 ;;
  13) echo "needs info → answer, then re-wait" >&2; exit 1 ;;
  *)  echo "unexpected ($status) → stop and surface" >&2; exit 1 ;;
esac
```

Notes:

- A `single`/`multi` schema needs `2..=12` options with unique ids; `binary`
  schemas must have **empty** options (use pattern 1 instead). See
  [decision-schemas.md](decision-schemas.md).
- The human decides a schema Proposal with
  `gk approve <id> --option <id>` (repeat `--option` for multi-select). That
  `--option` is the approver's *input* (sent as `selected_option_ids`).
- Read the chosen option(s) back from the **`decided_options`** array in the
  `--json` output — each item is an option object (`id`, `label`, `effect`). Do
  not read `selected_option_ids`; that is the request field, not the response.
  Always pass `--json` so the result is machine-readable.

---

## 3. Ask questions / gather information

**When to use:** you need the human to *answer*, not just approve. Two shapes:

### 3a. Multi-option ask (you already know the choices)

Present the questions as a single-select or multi-select schema and read the
answer back — same mechanics as pattern 2. A worked single-select ask is in
[examples/ask-a-question.sh](examples/ask-a-question.sh); a ready-made
multi-select schema is in
[examples/decision-multi-question.json](examples/decision-multi-question.json).

### 3b. `needs_info` round-trip (open-ended back-and-forth)

If a human replies **needs info** rather than deciding, `gk wait` exits `13`.
That is not a rejection — it is a request to supply more context. Answer in the
thread with `gk comment`, then `gk wait` again. Loop until the decision settles.

```bash
id=$(gk propose "Approve the customer data export" \
  --summary "Export of one customer's full account data on their request." \
  --channel compliance \
  --json | { command -v jq >/dev/null 2>&1 \
      && jq -r '.id' \
      || sed -n 's/.*"id":"\([^"]*\)".*/\1/p'; })

# Bound the rounds, and FAIL CLOSED if it never settles — never fall through to
# "success" just because the loop ran out.
settled=0
for _ in 1 2 3; do
  gk wait "$id" --for 30m
  case $? in
    0)  echo "approved → run the export"; settled=1; break ;;
    15) echo "resolved → act on decided_options"; settled=1; break ;;
    10) echo "rejected → do NOT export" >&2; exit 1 ;;
    11) echo "timed out → no human answered" >&2; exit 1 ;;
    13)
      # Human asked a question. Supply the missing detail, then wait again.
      gk comment "$id" "Export scope: account profile + order history, CSV, no payment tokens."
      continue
      ;;
    *)  echo "unexpected → stop and surface" >&2; exit 1 ;;
  esac
done
if [ "$settled" -ne 1 ]; then
  echo "needs-info loop exhausted with no decision → escalate to a human; do NOT export" >&2
  exit 1
fi
```

Notes:

- `gk comment <ID> <BODY>` accepts `-` to read the body from stdin (useful for
  multi-line answers via a heredoc).
- Cap the loop so a stuck thread cannot spin forever; surface to the operator
  after a few rounds instead of busy-polling.
- Use `gk timeline <ID>` to read what the human actually asked before you answer.

---

## 4. Time-boxed access grant

**When to use:** the agent needs elevated access for a bounded window — a
production credential, a deploy scope, a maintenance toggle — and you want it to
expire automatically. The human grants a duration on approval; act, then let the
grant lapse.

```bash
gk propose "Grant prod DB write access for the data backfill" \
  --summary "Backfill needs write access to the prod orders table." \
  --consequence "Agent gets time-boxed write access to prod; expires on its own." \
  --channel infra \
  --attach backfill-plan.md \
  --valid-for 1h \
  --wait --json
case $? in
  0)  run_backfill ;;                                       # approved → act now
  10) echo "rejected → do NOT touch prod" >&2; exit 1 ;;
  11) echo "timed out → no human answered" >&2; exit 1 ;;
  *)  echo "unexpected ($?) → stop and surface" >&2; exit 1 ;;
esac
```

Notes:

- `--valid-for <DUR>` bounds how long the **Proposal** stays open for a decision
  (capped by the channel max). It does not grant anything by itself.
- The **Grant duration** is set by the approver: `gk approve <id> --grant 1h`
  (also channel-capped). On a schema Proposal, a `grant` effect can carry
  `grant_duration_seconds` and a `scope_label` so the duration is baked into the
  chosen option — see [decision-schemas.md](decision-schemas.md).
- Attach the plan so the human can scope the grant precisely.

---

## 5. CI/CD deploy gate

**When to use:** a pipeline step must wait for a human before shipping to
production. Make approval a normal pipeline gate: exit `0` runs the deploy, any
other exit fails the job.

```bash
VER="${GITHUB_SHA:-$(git rev-parse --short HEAD)}"

gk propose "Deploy $VER to prod" \
  --summary "Promote build $VER from staging to production." \
  --consequence "Build $VER goes live in prod." \
  --channel deploys \
  --var version="$VER" \
  --attach plan.md \
  --wait --json
status=$?
case $status in
  0)  ./scripts/deploy-prod.sh "$VER" ;;   # approved → ship it
  10) echo "::error::deploy rejected by reviewer" >&2; exit 1 ;;
  11) echo "::error::deploy approval timed out" >&2; exit 1 ;;
  13) echo "::error::reviewer needs info — answer in the thread and re-run" >&2; exit 1 ;;
  *)  echo "::error::gate failed (exit $status)" >&2; exit "$status" ;;
esac
```

Notes:

- `--var <K=V>` (repeatable) attaches typed variables to the Proposal (numeric →
  int, `true`/`false` → bool, else string); the channel's Approval policy can
  reference them.
- Exiting non-zero on every code except `0` is what makes the pipeline **block**
  instead of silently shipping unapproved code.
- Pair with pattern 6 so a re-run of the same pipeline does not open a duplicate
  Proposal.

Full runnable script: [examples/ci-deploy-gate.sh](examples/ci-deploy-gate.sh).

---

## 6. Idempotency & retries

**When to use:** the caller may run more than once — a retried CI job, an agent
loop, an at-least-once queue. You want one Proposal per logical request, and you
want network blips to be retryable without ever re-asking after a decision.

```bash
KEY="deploy-prod-${VER}"   # stable per logical request

attempt=0
while :; do
  attempt=$((attempt + 1))
  gk propose "Deploy $VER to prod" \
    --summary "Promote build $VER to production." \
    --consequence "Build $VER goes live in prod." \
    --channel deploys \
    --idempotency-key "$KEY" \
    --wait --json
  status=$?
  case $status in
    0)  ./scripts/deploy-prod.sh "$VER"; break ;;   # approved
    10) echo "rejected → do NOT deploy" >&2; exit 1 ;;     # never retry a rejection
    4)  # network/5xx: transient. Retry with the SAME idempotency key.
        if [ "$attempt" -lt 5 ]; then sleep $((attempt * 5)); continue; fi
        echo "network error persisted → give up" >&2; exit 1 ;;
    11) echo "timed out → no human answered" >&2; exit 1 ;;
    *)  echo "unexpected ($status) → stop and surface" >&2; exit 1 ;;
  esac
done
```

Notes:

- `--idempotency-key <K>` makes re-sends with the same key resolve to the **same**
  Proposal instead of creating a duplicate. Derive it from the logical request
  (commit, ticket id), not the wall clock.
- Retry **only** on exit `4` (network / 5xx) — those are transient. Use backoff.
- **Never** retry on `10` (rejected) or `6` (conflict): a no is a no, and a
  conflict means the decision is already settled or not pending. Surface those.
- A retry after an approval is harmless when the same `--idempotency-key` is
  reused: you re-read the existing approved Proposal rather than asking again.

---

## 7. One-time agent identity

**When to use:** before any of the patterns above, the agent needs its own
scoped identity — a **bot** with a key limited to creating and reading
Proposals, not a human's full-access login. Do this once at setup.

```bash
# 1. Create the bot (run by a human/operator with admin rights).
gk bots create "deploy-agent"

# 2. Mint a narrowly-scoped key for that bot. Capture the secret it prints —
#    it is shown once.
gk bots keys create deploy-agent agent-key \
  --scope proposal.create \
  --scope proposal.read

# 3. Hand the agent its identity via env (store the secret in a secrets manager).
export GATEKEEPER_URL="https://app.gatekeeper.now"
export GATEKEEPER_TOKEN="<the-secret-from-step-2>"

# 4. Preflight: both must exit 0 before the agent does real work.
gk health   || { echo "server unreachable / unauthenticated" >&2; exit 1; }
gk whoami   || { echo "token invalid → check GATEKEEPER_TOKEN" >&2; exit 1; }
```

Notes:

- A requester agent only needs `proposal.create` and `proposal.read`. Do **not**
  give it `--scope '*'` (admin) or decision scopes — it asks, it does not decide.
- `GATEKEEPER_TOKEN` and `GATEKEEPER_URL` are read from the environment; flags
  override env, which overrides the config file at
  `~/.config/gatekeeper/config.toml`.
- A failed preflight maps to exit `3` (auth/config) or `4` (network) — handle
  both before proceeding. Full setup, including the human login path, is in
  [setup.md](setup.md).
