# Design — `gatekeeper` agent skill (standalone, installable, cross-runtime)

**Date:** 2026-06-29
**Status:** Approved (brainstorming → spec)
**Owner:** Mohammed Sazid Al Rashid `<sazidozon@gmail.com>` · 99 Systems

---

## 1. Summary

Build an **installable, open-source skill** that teaches AI agents how to use the
Gatekeeper `gk` CLI to put a human in the loop. The skill triggers *before* an agent
does something irreversible, risky, or ambiguous, and routes the request to a human
for approval, a decision, a permission grant, or an answer — blocking on the human's
verdict via `gk propose … --wait`, then branching on the process exit code.

The deliverable is a **standalone git repository** (`gatekeeper-skill`) that:

- ships one consolidated skill (`skills/gatekeeper/`) portable to any agent runtime;
- packages that skill as a **Claude Code plugin** *and* ships **native manifests** for
  Codex, Cursor, opencode, Kimi, and pi;
- **bundles the `gk` binary** via a layered installer (fetch-from-Releases, vendored
  air-gapped binaries, and deferral to a native `gk self-update` when present);
- is correct: every command, flag, exit code, and JSON shape in the skill is verified
  against the real `gk` source / `--help` output before publish.

## 2. Goals

1. An agent that has the skill installed reliably **asks a human before** a force-push,
   prod deploy, data deletion, money movement, external comms, or any action it judges
   irreversible/ambiguous — instead of just doing it.
2. The skill is **accurate**: it documents the real `gk` command surface (verified
   against source and live `--help`), especially the `propose --wait` → exit-code loop.
3. The skill is **installable in one step** on each supported runtime, and the `gk`
   binary it depends on is obtainable + updatable through the bundled installer.
4. The repo is **publish-ready** as MIT open source (clean history, README, LICENSE,
   verification script, tests doc).

## 3. Non-goals (v1)

- **Approver/decider depth.** The skill is requester-focused (the *ask* side). It notes
  that the same CLI can `approve`/`reject`/`info` and points to the command reference,
  but does not teach review workflows in depth.
- **Build-from-source install layer.** Explicitly dropped; the installer relies on
  prebuilt releases + vendored binaries, not a Rust toolchain.
- **Gemini CLI / GitHub Copilot CLI manifests.** Left as documented, low-effort
  follow-ups (the portable `SKILL.md` already works there by copy).
- **Auto-publishing** to a marketplace / package registry. The repo is publish-*ready*;
  pushing it public is a later manual step.

## 4. Canonical vocabulary (use these terms exactly)

From `gatekeeper/docs/source-of-truth/gatekeeper-terminology.md` and the marketing site:

- **Proposal** — the central object; a structured request for permission/decision/review.
- **Channel** — required container a proposal routes to (`--channel <slug>`).
- **Decision** — a recorded action on a proposal: `approve`, `reject`, `needs_info`,
  `cancel` (and schema-`resolved`).
- **Grant** — time-boxed access/permission returned on approval (`--grant 1h`).
- **Approval policy** — `ANY_ONE` (default), `ALL`, `THRESHOLD`.
- **Decision schema** — requester-defined outcome shape: binary / single-select /
  multi-select / typed effects (`--decision-schema`, decided with `--option`).
- **Ledger** — append-only, hash-chained, Ed25519-signed audit record.
- **Requester / Approver / Reviewer** — actors. The agent is the *requester*.

Framing (site's voice): *"Gate the irreversible parts, let the agent run free on the
reversible work."* Prefer "ask before consequential moves" over "restrict the agent."

## 5. The `gk` surface the skill depends on (source-verified)

Crate: `gatekeeper/backend/crates/gatekeeper-cli` (binary `gk`). The skill leans on:

### 5.1 The core loop — `gk propose … --wait --json`

```
gk propose "<title>" [summary] \
  --consequence "<what happens if approved>" \
  --channel <slug> \
  --var key=value ... \
  --attach <file> ... \
  --valid-for 30m \
  --wait [15m] \
  --json
```

`--wait` polls `GET /v1/proposals/{id}` (1s→5s backoff) until the proposal settles or the
deadline passes, then **exits with a status code the agent branches on.**

### 5.2 Exit codes (`src/exit.rs`) — the spine of the skill

| Code | Meaning (for the agent) |
|----:|--------------------------|
| `0`  | **Approved** → proceed |
| `10` | **Rejected** → do not proceed |
| `11` | **Timed out** → no human answered in the window |
| `12` | Cancelled |
| `13` | **Needs info** → human asked a question; answer and re-propose |
| `15` | Resolved (decision-schema outcome recorded) |
| `14` | Still pending at the `--wait` deadline |
| `2`  | Usage error (bad flags) |
| `3`  | Config/auth error (no token, 401/403) |
| `4`  | Network error / server unreachable / 5xx |
| `5`  | Not found · `6` Conflict · `9` Upgrade required (HTTP 402) |
| `7`  | Ledger chain invalid · `8` Ledger drift |

**Hard rule taught by the skill:** *proceed only on exit `0`.* Any other code = stop and
handle (retry on `4`, fix auth on `3`, surface rejection on `10`, etc.).

### 5.3 Decision schemas (multi-question / options)

`gk propose --decision-schema <file|->` attaches a JSON schema; approvers pick outcomes
with `gk approve <id> --option <id> …`. **The exact JSON shape is to be verified against
source/web before writing examples** (the exploration agents *inferred* it). Candidate
shape: `{ "selection_mode": "binary|single|multi", "options": [ … ], … }` with typed
effects. This verification is a blocking task in the plan (see §11).

### 5.4 Auth & config

- Flags / env: `--url`/`GATEKEEPER_URL` (default `https://app.gatekeeper.now`),
  `--token`/`GATEKEEPER_TOKEN`, `--actor-id`/`GATEKEEPER_ACTOR_ID`,
  `--actor-type`/`GATEKEEPER_ACTOR_TYPE`, `--json`, `-q/--quiet`, `--no-color`/`NO_COLOR`.
- Config file: `~/.config/gatekeeper/config.toml` (or `$XDG_CONFIG_HOME/...`), 0600.
  Precedence: flags > env > config file.
- Login: `gk login <url> --email you@co` (mints + saves a key) **or**
  `gk login <url> --token gkak_…`. `gk whoami` shows server-side identity. `gk health`
  checks reachability.
- **Agent identity:** `gk bots create <name>` → `gk bots keys create <bot> <name>
  --scope proposal.create --scope proposal.read` → store as the agent's secret
  (`GATEKEEPER_TOKEN`). Bot keys default to non-admin scopes.

### 5.5 Supporting commands the recipes use

`gk ls [status]`, `gk show <id> [--web]`, `gk timeline <id>`, `gk wait <id> --for <dur>`,
`gk comment <id> <body>`, `gk artifacts add|upload|ls|get`, `gk keys …`, `gk bots …`,
`gk ledger verify`, `gk completions`, `gk version`, `gk manpage`.

## 6. Repository layout

```
gatekeeper-skill/
├── README.md                      # what it is · per-runtime install · 60s quickstart · gk install
├── LICENSE                        # MIT
├── CHANGELOG.md
├── .gitignore
│
├── skills/
│   └── gatekeeper/                # the portable skill unit (copy into any runtime)
│       ├── SKILL.md               # frontmatter + body (the heart)
│       ├── command-reference.md   # full command/flag/exit-code/env/JSON cheatsheet
│       ├── decision-schemas.md    # binary/single/multi/typed-effect JSON, verified
│       ├── patterns.md            # recipes: gate · permission · info-gathering · CI · grants
│       ├── setup.md               # install gk · auth · bot identity · preflight
│       └── examples/
│           ├── gate-irreversible-action.sh
│           ├── ask-a-question.sh
│           ├── decision-multi-question.json
│           └── ci-deploy-gate.sh
│
├── .claude-plugin/                # Claude Code packaging
│   ├── plugin.json
│   └── marketplace.json
├── .codex-plugin/                 # Codex packaging
│   └── plugin.json (+ skill link)
├── .cursor-plugin/                # Cursor
├── .opencode/                     # opencode
├── .kimi-plugin/                  # Kimi
├── .pi/                           # pi
├── AGENTS.md -> skills/gatekeeper/SKILL.md   # cross-runtime instruction-file convention
│
├── install/
│   ├── install.sh                 # POSIX installer (fetch-release → vendored fallback)
│   ├── install.ps1                # Windows installer
│   ├── gk-update.sh               # self-update: native `gk self-update` if present, else re-fetch
│   └── checksums.txt              # SHA256 of release/vendored binaries
├── bin/                           # vendored binaries (air-gapped); only REAL platforms present
│   └── <os>-<arch>/gk             # e.g. darwin-arm64/gk (host-built, real)
│
├── scripts/
│   └── verify-skill.sh            # frontmatter valid · links resolve · shellcheck examples
├── tests/
│   └── TESTING.md                 # subagent baseline-vs-skill pressure scenarios
│
├── .github/
│   └── workflows/
│       └── release.yml            # cross-compile gk matrix → Releases + checksums
└── docs/
    └── design/2026-06-29-gatekeeper-skill-design.md   # this file
```

**Portability model:** `skills/gatekeeper/` is the single source of truth. Each runtime
manifest references that same directory; `SKILL.md` speaks in actions ("ask a human",
"run the command"), not one runtime's tool names, so it ports cleanly.

## 7. `SKILL.md` — content design

**Frontmatter description** (triggering is carried here, not by the name):

> *Use when an AI agent needs a human to approve, decide, grant permission, or answer a
> question before an irreversible, risky, or ambiguous action — force-push, production
> deploy, deleting data or backups, moving money, sending external comms, granting
> access. Routes the ask to a human through the Gatekeeper `gk` CLI and blocks on their
> verdict (process exit code = proceed / stop).*

**Body sections:**

1. **When to use / the gate pattern** — run free on reversible work; gate the
   consequential parts. A red-flag trigger table (force-push, `DROP`, prod deploy,
   refund/payment, mass email, `rm -rf`, rotating prod creds, deleting backups …).
2. **The one command that matters** — `gk propose … --wait --json`, then a copy-paste
   exit-code branch (`0` proceed · `10` rejected · `11` timed out · `13` needs-info ·
   `3` auth · `4` retry). This is the spine; everything else supports it.
3. **Decision tree (graphviz `dot`)** — reversible & cheap-to-undo? → just do it.
   Otherwise gate, and choose the *kind* of ask: binary approval · choose-an-option ·
   ask question(s) · time-boxed grant.
4. **Four recipes (inline, brief; deep versions in `patterns.md`)**
   a. Permission gate for an irreversible action (binary approve/reject, block, branch).
   b. Decision among options (single-select schema → read selected option).
   c. Ask one or many questions / gather info (multi-question schema, or `needs_info`
      loop: human requests info → agent `gk comment`s the answer → re-`wait`).
   d. Time-boxed access grant (`--grant`), with evidence attached (`--attach` diff/plan).
5. **Exit codes** — the canonical table; pointer to `command-reference.md`.
6. **Preflight & identity** — `gk health` / `gk whoami`; if unset, point to `setup.md`
   (bot key + `GATEKEEPER_URL`/`GATEKEEPER_TOKEN`).
7. **Hard rules / anti-patterns** — proceed only on `0`; never fabricate/assume approval;
   never bypass the gate once chosen; always `--json` for parsing; always a real
   `--consequence`; don't busy-poll (use `--wait`); choose the right `--channel`; set a
   sane `--valid-for`/`--wait`.
8. **Pointers** to the reference files and the one-line "the CLI can also decide" note.

## 8. Binary delivery & self-update

Layered, in priority order (matches the user's selection — no build-from-source layer):

1. **Fetch from Releases (primary).** `install.sh`/`install.ps1` detect `<os>-<arch>`,
   download `gk` from a **configurable** release base (`GK_RELEASE_BASE`, default the
   project's GitHub Releases), verify SHA256 against `install/checksums.txt`, install to
   `~/.local/bin/gk` (or a `--prefix`), and print PATH guidance.
2. **Vendored binaries (air-gapped fallback).** If a real binary exists under
   `bin/<os>-<arch>/gk`, the installer uses it without network. **Only platforms we can
   actually build are vendored** (host = darwin-arm64 built for real during
   implementation); others are absent and fall through to fetch. No placeholder/fake
   binaries — ever.
3. **Self-update (`gk-update.sh`).** If the installed `gk` exposes a native
   `self-update`/`update` subcommand, defer to it. Otherwise re-run the fetch path
   against the latest release tag. (A native `gk self-update` is a forward-looking item;
   the skill defers to it when present.)

**Release workflow (`.github/workflows/release.yml`):** cross-compile `gk` for the matrix
(darwin arm64/x64, linux x64/arm64, windows x64) on tag, emit checksums, attach to a
GitHub Release. The workflow builds from the **gatekeeper** source — wired via a
documented checkout/submodule + token (flagged TODO until the repos are public). The
installer's configurable base means it can point at either repo's Releases.

## 9. Per-runtime manifests

`skills/gatekeeper/` is shared; manifests are thin wrappers (parity with the superpowers
reference repo):

- **Claude Code** — `.claude-plugin/plugin.json` + `.claude-plugin/marketplace.json`
  (enables `/plugin marketplace add <repo>` then `/plugin install gatekeeper`).
- **Codex** — `.codex-plugin/` + root `AGENTS.md` symlink to `SKILL.md`.
- **Cursor** — `.cursor-plugin/`. **opencode** — `.opencode/`. **Kimi** — `.kimi-plugin/`.
  **pi** — `.pi/`.
- README documents the **manual copy** path for any other runtime (incl. Gemini/Copilot):
  copy `skills/gatekeeper/` into the runtime's skills dir (many recognize
  `~/.agents/skills/`).

## 10. Verification & tests

- **`scripts/verify-skill.sh`** (mechanical, CI-able): every `SKILL.md`/reference file
  has valid YAML frontmatter; all internal links resolve; all `examples/*.sh` are
  `shellcheck`-clean; JSON examples parse.
- **`tests/TESTING.md`** (writing-skills style, human/agent-run): baseline-vs-skill
  pressure scenarios proving an agent reaches for `gk` before a risky action (e.g. "the
  user told you to force-push to main" → baseline just does it; with skill → proposes and
  waits). Documented, not CI-automated (no model in CI).
- **Accuracy pass:** build `gk` locally, run `gk <cmd> --help` for every command, and
  reconcile `command-reference.md`, the exit-code table, and all examples against real
  output before publish.

## 11. Implementation milestones (for the plan)

1. **Accuracy harness** — build `gk` (`cargo build -p gatekeeper-cli --release`), capture
   every `--help`, and **verify the decision-schema JSON shape** from source/web. Output:
   a verified facts file the content is written from. *(Blocking — content depends on it.)*
2. **Repo skeleton** — README, LICENSE (MIT), .gitignore, CHANGELOG, dir tree.
3. **SKILL.md + reference files** — written from the verified facts (§7).
4. **examples/** — runnable, shellcheck-clean snippets matching the recipes.
5. **Claude Code packaging** — plugin.json + marketplace.json; validate install locally.
6. **Other runtime manifests** — Codex, Cursor, opencode, Kimi, pi + AGENTS.md.
7. **Installer + self-update** — install.sh/.ps1, gk-update.sh, checksums; vendor the
   real host binary; configurable release base.
8. **Release workflow** — cross-compile matrix → Releases (source wiring flagged TODO).
9. **verify-skill.sh + TESTING.md**, run the mechanical verifier green.
10. **Final review** — self-review for placeholders/contradictions; publish-readiness.

## 12. Open assumptions (correct before publish)

- Manifest identity: author `Mohammed Sazid Al Rashid <sazidozon@gmail.com>`, owner
  `99 Systems`, homepage `https://github.com/Ninetynine-Systems/gatekeeper-skill`.
- Default server URL `https://app.gatekeeper.now` (from `gk` default).
- The decision-schema JSON shape — **must be source-verified in milestone 1** before any
  example is written.
- `gk` has no native `self-update` today; the skill defers to one if/when it ships.
