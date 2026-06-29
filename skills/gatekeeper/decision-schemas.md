# Decision schemas

A **Decision schema** turns a Proposal from a plain yes/no into a structured question. You hand it to `gk propose` with `--decision-schema <FILE|->` (use `-` to read the JSON from stdin). The human Approver then picks one or more **options**, and each option carries an **effect** that decides what the agent gets back: a Grant, a denial, a request for more info, or just a recorded choice.

Use this when "approve/reject" is too blunt — when the human needs to *choose among options*, *answer a question*, or *grant time-boxed access* as part of the same decision.

## The shape

```json
{
  "selection_mode": "binary | single | multi",
  "options": [
    {
      "id": "<[a-z0-9_-], 1..=64>",
      "label": "<1..=80>",
      "description": "<optional, <=280>",
      "effect": { "kind": "grant", "grant_duration_seconds": 3600, "scope_label": "prod" }
    }
  ]
}
```

## Three selection modes

- **`binary`** — a plain approve/reject. `options` **MUST** be empty (or absent). This is the default mental model; you rarely need a schema at all for it.
- **`single`** — the Approver picks exactly **one** option. Requires **2..=12** options with unique ids.
- **`multi`** — the Approver picks **one or more** options. Requires **2..=12** options with unique ids. Every option's effect must be `grant` or `deny`, with **≤1 `deny`** and **≥1 `grant`**.

## Four effect kinds

Each option's `effect` has a `kind`:

- **`grant`** — approve and hand back a Grant. Optional `grant_duration_seconds` (must be `>0`); optional `scope_label` (`<=64` chars). A `scope_label` must be **unique among grant options** in the schema.
- **`deny`** — reject this path. Resolves the Proposal as rejected.
- **`needs_info`** — the human is asking for more before deciding. Resolves the Decision as **needs info** (exit `13`): answer with `gk comment`, then re-`gk wait`.
- **`record`** — capture the choice but grant nothing. Optional `value`. Resolves the Proposal as **resolved** (exit `15`).

## Validation rules (frozen)

- **`binary`** → `options` MUST be empty.
- **`single`** / **`multi`** → **2..=12** options, ids unique.
- **`multi`** → every option is `grant` or `deny`; **≤1 `deny`**; **≥1 `grant`**.
- `id` matches `[a-z0-9_-]`, length `1..=64`. `label` length `1..=80`. `description` (optional) `<=280`.
- `grant_duration_seconds` (optional) must be `>0`. `scope_label` (optional) `<=64`, unique among grant options.

## Example 1 — binary (plain approve/reject)

`options` is empty. This is the explicit form of the default; most binary gates omit the schema entirely.

```json
{
  "selection_mode": "binary",
  "options": []
}
```

```bash
gk propose "Force-push to main to fix history" \
  --consequence "Rewrites shared history on main" \
  --channel infra --wait --json
# exit 0 → approved → proceed; exit 10 → rejected → stop
```

## Example 2 — single-select (grant + deny)

The Approver picks exactly one. Each option's effect determines the outcome: a time-boxed Grant or an outright denial.

```json
{
  "selection_mode": "single",
  "options": [
    {
      "id": "grant-1h",
      "label": "Grant prod access for 1 hour",
      "description": "Temporary read/write to the prod cluster.",
      "effect": { "kind": "grant", "grant_duration_seconds": 3600, "scope_label": "prod" }
    },
    {
      "id": "grant-15m",
      "label": "Grant prod access for 15 minutes",
      "effect": { "kind": "grant", "grant_duration_seconds": 900, "scope_label": "prod-short" }
    },
    {
      "id": "deny",
      "label": "Deny access",
      "effect": { "kind": "deny" }
    }
  ]
}
```

## Example 3 — multi-select (≥1 grant, ≤1 deny)

The Approver may pick several options. In `multi` mode every effect must be `grant` or `deny`, with at most one `deny` and at least one `grant`.

```json
{
  "selection_mode": "multi",
  "options": [
    {
      "id": "deploy-api",
      "label": "Deploy the API service",
      "effect": { "kind": "grant", "scope_label": "api" }
    },
    {
      "id": "deploy-web",
      "label": "Deploy the web frontend",
      "effect": { "kind": "grant", "scope_label": "web" }
    },
    {
      "id": "run-migrations",
      "label": "Run database migrations",
      "effect": { "kind": "grant", "grant_duration_seconds": 1800, "scope_label": "migrations" }
    },
    {
      "id": "skip-all",
      "label": "Deploy nothing",
      "effect": { "kind": "deny" }
    }
  ]
}
```

## The decide side

A human settles a schema Proposal by approving with one or more `--option` ids:

```bash
# single-select: pick one option
gk approve <id> --option grant-1h

# multi-select: repeat --option for each chosen path
gk approve <id> --option deploy-api --option deploy-web --option run-migrations
```

On the agent side, the chosen options come back in the **`decided_options`** array of the `--json` response — each item is an option object with `id`, `label`, and `effect`. Read `decided_options[].id` to know exactly what the human picked, then act only on those paths.

> Field direction matters: `--option` / `selected_option_ids` is the approver's **input** (what they send). `decided_options` is the **output** the server returns to you. Reading `selected_option_ids` from the response gets you nothing — it isn't there.

## `record` and `needs_info`

Two effects don't grant anything — handle their exit codes deliberately:

- **`record` → exit `15` (`resolved`).** Use it to *capture a choice that grants nothing*: the human made a call and the Proposal is settled, but no Grant was issued. **Exit `15` is a real, actionable human decision — not a "stop."** Read `decided_options[].id` and act on the choice the human recorded (e.g. which strategy to use); just don't treat it as authorization to do something *else*. The contrast with exit `0` is only that `15` granted no access. An optional `value` stores the recorded choice. (An agent that internalized "proceed only on `0`" would wrongly ignore a deliberate human choice here — see SKILL.md §5.)
- **`needs_info` → exit `13` (`needs info`).** The human wants more before deciding. The agent answers with `gk comment <id> <body>` (or `gk comment <id> -` for stdin), then re-runs `gk wait <id>` to block on the now-updated Decision. Never fabricate the missing detail or treat `needs_info` as approval.

## See also

- [command-reference.md](command-reference.md) — every `gk` flag, exit code, and env var.
- [patterns.md](patterns.md) — runnable recipes that wrap these schemas.
- [SKILL.md](SKILL.md) — the core gate pattern and when to reach for a schema.
