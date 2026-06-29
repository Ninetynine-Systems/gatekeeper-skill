# `gk` command reference

The complete cheatsheet for the Gatekeeper `gk` CLI (binary `gk` v0.1.0). The agent
is the **Requester**: it proposes, reads, and waits. Decider commands are listed
for completeness but are run by humans (**Approvers**/**Reviewers**).

Gate the irreversible parts; let the agent run free on the reversible work.

For the JSON shape of a `--decision-schema` file, see
[decision-schemas.md](decision-schemas.md).

---

## Global flags, env, and config

Every command accepts these global flags:

| Flag | Env | Default | Meaning |
|------|-----|---------|---------|
| `--url <URL>` | `GATEKEEPER_URL` | `https://app.gatekeeper.now` | Server base URL |
| `--token <TOKEN>` | `GATEKEEPER_TOKEN` | — | API token (bot key for agents) |
| `--actor-id <ID>` | `GATEKEEPER_ACTOR_ID` | — | Acting identity id |
| `--actor-type <TYPE>` | `GATEKEEPER_ACTOR_TYPE` | — | Acting identity type |
| `--json` | — | off | Machine-readable JSON to stdout |
| `-q, --quiet` | — | off | Suppress non-essential output |
| `--no-color` | `NO_COLOR` | off | Disable ANSI color (honors `NO_COLOR`) |
| `-h, --help` | — | — | Print help |
| `-V, --version` | — | — | Print version |

**Config file:** `~/.config/gatekeeper/config.toml` (or `$XDG_CONFIG_HOME/gatekeeper/config.toml`),
created with mode `0600`.

**Precedence:** flags > env > config.

---

## Exit codes (frozen contract)

An agent proceeds **only on exit `0`**. Every other code is handled
(stop / retry / answer) — never ignored.

| Code | Name | Meaning |
|----:|------|---------|
| 0 | Ok | success; decision = **approved** → proceed |
| 2 | Usage | bad flags/args |
| 3 | Config | auth/config (no token, 401/403) |
| 4 | Network | unreachable / 5xx |
| 5 | NotFound | 404 |
| 6 | Conflict | 409 (e.g. duplicate decision, not pending) |
| 7 | LedgerInvalid | chain verify failed |
| 8 | LedgerDrift | chain intact, live row drifted |
| 9 | UpgradeRequired | HTTP 402 |
| 10 | Rejected | decision = rejected |
| 11 | TimedOut | decision = timed out |
| 12 | Cancelled | decision = cancelled |
| 13 | NeedsInfo | decision = needs info |
| 14 | StillPending | still pending at `--wait` deadline |
| 15 | Resolved | decision-schema `record` option settled it (granted nothing) |

`--wait` / `wait` map status → code: approved→0, rejected→10, timed_out→11,
cancelled→12, needs_info→13, resolved→15, pending/unknown→14.

---

## JSON output

Pass `--json` and the command writes a single JSON object to **stdout**. On error,
the process exits non-zero and writes to **stderr** a JSON object shaped:

```json
{ "error": { "code": "...", "message": "..." } }
```

Parse stdout for results; branch on the exit code (table above) for the verdict.

---

## Setup / Auth

| Command | What it does |
|---------|--------------|
| `gk version` | Print the CLI version |
| `gk health` | Check server reachability (exit 0 = healthy) |
| `gk login [URL] [--token T] [--email E]` | Authenticate and store config (human path) |
| `gk logout` | Clear stored credentials |
| `gk whoami` | Show the current identity (exit 0 = authenticated) |
| `gk completions <bash\|zsh\|fish>` | Print a shell completion script |
| `gk manpage` | Print the man page |

Agents skip `gk login` and instead set `GATEKEEPER_URL` + `GATEKEEPER_TOKEN`
(a scoped bot key) in the environment. See [setup.md](setup.md).

---

## Propose / Read

### `gk propose <TITLE> [SUMMARY_POS]`

Create a Proposal. `SUMMARY_POS` accepts `-` to read the summary from stdin.

| Flag | Default | Meaning |
|------|---------|---------|
| `--summary <S>` | — | One-line summary |
| `--consequence <C>` | summary | What happens if a human approves |
| `--source <S>` | `cli` | Origin label |
| `--action <A>` | `propose` | Action label |
| `--channel <SLUG>` | — | Target Channel |
| `--meta <K=V>` | — | Metadata key/value (repeatable) |
| `--approval-policy <ANY_ONE\|ALL\|THRESHOLD>` | `ANY_ONE` | Approval policy |
| `--threshold <N>` | — | Approver count for `THRESHOLD` |
| `--approver <ID>` | — | Required Approver (repeatable) |
| `--valid-for <DUR>` | — | Validity window (capped by channel max) |
| `--idempotency-key <K>` | — | Dedupe key for safe retries |
| `--wait [DUR]` | `15m` | Block until decided (or deadline) |
| `--attach <FILE>` | — | Attach evidence file (repeatable) |
| `--var <K=V>` | — | Typed client variable (repeatable) |
| `--decision-schema <FILE\|->` | — | Decision schema (`-` = stdin) |

`--var` typing: numeric → int, `true`/`false` → bool, otherwise string.

### Reading

| Command | What it does |
|---------|--------------|
| `gk ls [STATUS]` | List proposals; `STATUS` ∈ `pending` (default) / `approved` / `rejected` / `needs_info` / `timed_out` / `cancelled` / `all`. Flags: `--channel`, `--limit`, `--offset` |
| `gk show <ID> [--web]` | Show one proposal (`--web` opens it in a browser) |
| `gk timeline <ID>` | Show the full activity timeline for a proposal |
| `gk wait <ID> [--for DUR]` | Block on an existing proposal until decided (default `15m`) |

---

## Decide

Run by Approvers/Reviewers (humans). Listed here for reference — the same `gk` CLI
that *asks* can also *decide*.

| Command | What it does |
|---------|--------------|
| `gk approve <ID>...` | Approve. Flags: `-m/--reason <T>`, `--grant <DUR>` (capped by channel max), `--option <ID>` (repeatable; schema proposals) |
| `gk reject <ID>...` | Reject. Flags: `-m/--reason <T>` |
| `gk info <ID>...` | Mark needs info. Flags: `-m/--reason <T>` |
| `gk cancel <ID>...` | Cancel. Flags: `-m/--reason <T>` |

`<ID>...` accepts `-` for stdin (one id per line). Bulk operations report
`N ok, M failed`. Decide a decision-schema proposal with
`gk approve <id> --option <id> [--option ...]` — see [decision-schemas.md](decision-schemas.md).

---

## Discuss / Evidence

| Command | What it does |
|---------|--------------|
| `gk comment <ID> <BODY\|->` | Add a comment (`-` reads the body from stdin) |
| `gk artifacts ls <PROPOSAL>` | List artifacts on a proposal |
| `gk artifacts add <PROPOSAL> <URL> [--name N] [--type MT]` | Attach an artifact by URL (`--type` default `text/html`) |
| `gk artifacts upload <PROPOSAL> <FILE> [--name N] [--type MT]` | Upload a file as an artifact |
| `gk artifacts get <PROPOSAL> <ARTIFACT_ID> [-o FILE]` | Download an artifact (`-o` writes to FILE) |

---

## Keys / Bots

| Command | What it does |
|---------|--------------|
| `gk keys create <NAME> [--expires DUR] [--scope S]...` | Create an API key (default scope `*`) |
| `gk keys ls` | List API keys |
| `gk keys revoke <ID>` | Revoke an API key |
| `gk bots create <DISPLAY_NAME>` | Create a bot account |
| `gk bots ls` | List bots |
| `gk bots disable <ID>` / `gk bots enable <ID>` | Disable / enable a bot |
| `gk bots keys create <BOT> <NAME> [--expires DUR] [--scope S]...` | Create a bot key. Default scopes `proposal.create,proposal.read,comment.create,artifact.create`; `--scope '*'` = admin |
| `gk bots keys ls <BOT>` | List a bot's keys |
| `gk bots keys revoke <BOT> <KEY_ID>` | Revoke a bot key |

The recommended agent identity is a bot with a key scoped
`--scope proposal.create --scope proposal.read`. See [setup.md](setup.md).

---

## Audit / Shell

| Command | What it does |
|---------|--------------|
| `gk members transfer-ownership <USER_ID>` | Transfer workspace ownership |
| `gk billing status` | Show billing/entitlement status |
| `gk ledger verify [--public-key B64] [--expect-head HASH] [--chain-only] [--proposal ID]` | Verify the tamper-evident Ledger chain |
| `gk completions <bash\|zsh\|fish>` | Print a shell completion script |
| `gk manpage` | Print the man page |

`gk ledger verify` exit codes: `7` LedgerInvalid (chain verify failed),
`8` LedgerDrift (chain intact but a live row drifted).
