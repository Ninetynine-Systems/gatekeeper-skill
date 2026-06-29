# Gatekeeper Agent Skill — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build the standalone, MIT-licensed, installable `gatekeeper` agent skill that teaches AI agents to put a human in the loop via the `gk` CLI — packaged for Claude Code + Codex/Cursor/opencode/Kimi/pi, with a layered `gk` binary installer.

**Architecture:** One portable skill (`skills/gatekeeper/`) is the single source of truth; thin per-runtime manifests reference it. A layered installer (`install/`) obtains `gk` (fetch-from-Releases → vendored air-gapped → defer to native `gk self-update`). All command/flag/exit-code/schema content is copied from the Verified Facts block below — never re-derived.

**Tech Stack:** Markdown (SKILL.md + references), JSON (manifests + schemas), POSIX sh + PowerShell (installer), GitHub Actions YAML (release), `shellcheck`/`jq`/`python3` for verification.

**Repo root:** `/Users/sazid/workspace/ninetyninesystems/gatekeeper-skill` (fresh git repo, branch `main`).

---

## Global Constraints

- **License:** MIT. Manifest identity: author `Mohammed Sazid Al Rashid <sazidozon@gmail.com>`, owner `99 Systems`, homepage `https://github.com/Ninetynine-Systems/gatekeeper-skill`.
- **Skill name:** `gatekeeper` (plugin name + SKILL.md `name:`).
- **No AI attribution** in any commit message or file.
- **Vocabulary (use verbatim):** Proposal, Channel, Decision, Grant, Approval policy (`ANY_ONE`/`ALL`/`THRESHOLD`), Decision schema, Ledger, Requester/Approver/Reviewer. The agent is the **Requester**.
- **Default server URL:** `https://app.gatekeeper.now`.
- **Hard rule the skill teaches:** an agent proceeds **only on exit `0`**; every other code is handled (stop/retry/answer), never ignored.
- **No placeholder/fake binaries** are ever committed. Only a real, host-built `gk` may go under `bin/<os>-<arch>/`.
- **Scope:** requester-focused (the *ask* side). Decider commands are listed in the reference but not taught in depth. Out of scope: build-from-source install layer, Gemini/Copilot manifests, auto-publish.
- **Commit after every task** with a conventional-commit message.

---

## Verified Facts (ground truth — copy from here; do not re-derive)

Source: `gatekeeper/backend/crates/gatekeeper-cli` (binary `gk` v0.1.0), `gatekeeper-core/src/decision_schema.rs`, `gatekeeper-cli/src/exit.rs`. Captured from live `--help` on 2026-06-29.

### Global flags (every command)
`--url <URL>` (env `GATEKEEPER_URL`, default `https://app.gatekeeper.now`) · `--token <TOKEN>` (env `GATEKEEPER_TOKEN`) · `--actor-id <ID>` (env `GATEKEEPER_ACTOR_ID`) · `--actor-type <TYPE>` (env `GATEKEEPER_ACTOR_TYPE`) · `--json` · `-q, --quiet` · `--no-color` (honors `NO_COLOR`) · `-h/--help` · `-V/--version`.
Config file: `~/.config/gatekeeper/config.toml` (or `$XDG_CONFIG_HOME/...`), mode 0600. Precedence: flags > env > config.

### Exit codes (frozen contract — `exit.rs`)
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
`--wait`/`wait` map status→code: approved→0, rejected→10, timed_out→11, cancelled→12, needs_info→13, resolved→15, pending/unknown→14.

### Commands (exact)
- `gk version` · `gk health` · `gk login [URL] [--token T] [--email E]` · `gk logout` · `gk whoami` · `gk completions <bash|zsh|fish>` · `gk manpage`.
- `gk propose <TITLE> [SUMMARY_POS]` flags: `--summary <S>`, `--consequence <C>` (defaults to summary), `--source <S>` (default `cli`), `--action <A>` (default `propose`), `--channel <SLUG>`, `--meta <K=V>` (repeat), `--approval-policy <ANY_ONE|ALL|THRESHOLD>` (default `ANY_ONE`), `--threshold <N>`, `--approver <ID>` (repeat), `--valid-for <DUR>` (capped by channel max), `--idempotency-key <K>`, `--wait [DUR]` (default `15m`), `--attach <FILE>` (repeat), `--var <K=V>` (repeat; numeric→int, `true`/`false`→bool, else string), `--decision-schema <FILE|->`. SUMMARY uses `-` for stdin.
- `gk ls [STATUS]` (STATUS ∈ `pending`(default)/`approved`/`rejected`/`needs_info`/`timed_out`/`cancelled`/`all`) `--channel`, `--limit`, `--offset`.
- `gk show <ID> [--web]` · `gk timeline <ID>` · `gk comment <ID> <BODY|->`.
- `gk approve|reject|info|cancel <ID>...` flags: `-m/--reason <T>`, `--grant <DUR>` (approve only; capped by channel max), `--option <ID>` (repeat; schema proposals). `<ID>...` accepts `-` for stdin (one id/line). Bulk → reports `N ok, M failed`.
- `gk wait <ID> [--for DUR]` (default `15m`).
- `gk artifacts ls <PROPOSAL>` · `add <PROPOSAL> <URL> [--name N] [--type MT(default text/html)]` · `upload <PROPOSAL> <FILE> [--name N] [--type MT]` · `get <PROPOSAL> <ARTIFACT_ID> [-o FILE]`.
- `gk keys create <NAME> [--expires DUR] [--scope S]...(default *)` · `keys ls` · `keys revoke <ID>`.
- `gk bots create <DISPLAY_NAME>` · `bots ls` · `bots disable|enable <ID>` · `bots keys create <BOT> <NAME> [--expires DUR] [--scope S]...` (default scopes `proposal.create,proposal.read,comment.create,artifact.create`; `--scope '*'` = admin) · `bots keys ls <BOT>` · `bots keys revoke <BOT> <KEY_ID>`.
- `gk members transfer-ownership <USER_ID>` · `gk billing status`.
- `gk ledger verify [--public-key B64] [--expect-head HASH] [--chain-only] [--proposal ID]`.

### Decision schema (authoritative — `decision_schema.rs`)
```json
{
  "selection_mode": "binary | single | multi",
  "options": [
    { "id": "<[a-z0-9_-], 1..=64>", "label": "<1..=80>", "description": "<optional, <=280>",
      "effect": { "kind": "grant", "grant_duration_seconds": 3600, "scope_label": "prod" } }
  ]
}
```
Effect `kind` ∈ `grant` (opt. `grant_duration_seconds`>0, opt. `scope_label`<=64, unique among grants) · `deny` · `needs_info` · `record` (opt. `value`).
Rules: **binary** → `options` MUST be empty. **single/multi** → 2..=12 options, unique ids. **multi** → every option `grant` or `deny`, ≤1 `deny`, ≥1 `grant`. Decide a schema proposal with `gk approve <id> --option <id> [--option ...]`.

### Agent identity (recommended setup)
`gk bots create deploy-agent` → `gk bots keys create <bot> agent-key --scope proposal.create --scope proposal.read` → export as `GATEKEEPER_TOKEN`; set `GATEKEEPER_URL`. Verify with `gk whoami` / `gk health`.

---

## File Structure

```
README.md · LICENSE · CHANGELOG.md · .gitignore
skills/gatekeeper/{SKILL.md, command-reference.md, decision-schemas.md, patterns.md, setup.md}
skills/gatekeeper/examples/{gate-irreversible-action.sh, ask-a-question.sh, decision-multi-question.json, ci-deploy-gate.sh}
.claude-plugin/{plugin.json, marketplace.json}
.codex-plugin/plugin.json · .cursor-plugin/plugin.json · .opencode/plugin.json · .kimi-plugin/plugin.json · .pi/plugin.json
AGENTS.md (pointer to the skill)
install/{install.sh, install.ps1, gk-update.sh, checksums.txt}
bin/<os>-<arch>/gk (real host build only)
scripts/verify-skill.sh
tests/TESTING.md
.github/workflows/release.yml
docs/design/2026-06-29-gatekeeper-skill-design.md (exists)
docs/plans/2026-06-29-gatekeeper-skill-implementation.md (this file)
```

---

### Task 1: Repo skeleton & metadata

**Files:** Create `LICENSE`, `README.md`, `CHANGELOG.md`. (`.gitignore` already exists.)

- [ ] **Step 1: LICENSE** — standard MIT text, year `2026`, copyright holder `99 Systems`.
- [ ] **Step 2: README.md** — sections: (1) one-paragraph what/why (gate irreversible agent actions, human approves via `gk`, blocks on verdict); (2) **Install** per runtime — Claude Code (`/plugin marketplace add Ninetynine-Systems/gatekeeper-skill` then `/plugin install gatekeeper`), and manual copy of `skills/gatekeeper/` into any runtime's skills dir (note `~/.agents/skills/` alias for Codex/Gemini/Copilot); (3) **Install `gk`** — `curl -fsSL …/install/install.sh | sh` (and `install.ps1`), with the configurable `GK_RELEASE_BASE` note + air-gapped vendored fallback; (4) **60-second quickstart** — the `gk propose … --wait --json` + exit-code branch (copy from Verified Facts); (5) supported runtimes table; (6) links to `skills/gatekeeper/SKILL.md` and references; (7) license line. Keep ≤ ~150 lines.
- [ ] **Step 3: CHANGELOG.md** — Keep-a-Changelog format, `## [Unreleased]` with an `### Added` bullet "Initial gatekeeper skill, installer, and per-runtime manifests."
- [ ] **Step 4: Verify** — `python3 -c "assert open('LICENSE').read().count('MIT')>=1"` and confirm README mentions `gk propose` and an exit-code branch. Expected: no error.
- [ ] **Step 5: Commit** — `git add -A && git commit -m "chore: repo skeleton, README, LICENSE (MIT), CHANGELOG"`.

---

### Task 2: `SKILL.md` — the core skill

**Files:** Create `skills/gatekeeper/SKILL.md`.

**Interfaces — Produces:** the canonical skill; later docs are linked from it via relative paths (`command-reference.md`, `decision-schemas.md`, `patterns.md`, `setup.md`, `examples/...`).

- [ ] **Step 1: Frontmatter** (exact):
```yaml
---
name: gatekeeper
description: Use when an AI agent needs a human to approve, decide, grant permission, or answer a question before an irreversible, risky, or ambiguous action — force-push, production deploy, deleting data or backups, moving money, sending external comms, granting access. Routes the ask to a human through the Gatekeeper `gk` CLI and blocks on their verdict (process exit code = proceed / stop).
---
```
- [ ] **Step 2: Body** — write these sections, drawing all command/exit facts from Verified Facts:
  1. **When to use / the gate pattern** — "run free on reversible work; gate the consequential parts." A red-flag trigger table (force-push to a shared branch, `DROP`/destructive SQL, prod deploy, refund/payment/transfer, mass/external email, `rm -rf` on real data, rotating prod credentials, deleting backups, granting prod access). Rule: if it's irreversible, expensive to undo, or you're unsure → gate it.
  2. **The one command that matters** — fenced block exactly:
```bash
gk propose "<title>" "<one-line summary>" \
  --consequence "<what happens if a human approves>" \
  --channel <slug> \
  --wait --json
case $? in
  0)  echo "approved → proceed" ;;          # exit 0
  10) echo "rejected → do NOT proceed" ;;   # exit 10
  11) echo "timed out → no human answered" ;;   # exit 11
  13) echo "needs info → answer & re-propose" ;; # exit 13
  3)  echo "auth error → check GATEKEEPER_TOKEN" ;; # exit 3
  4)  echo "network error → retry" ;;       # exit 4
  *)  echo "unexpected ($?) → stop and surface" ;;
esac
```
  3. **Decision tree (graphviz `dot`)** — reversible & cheap-to-undo? → just do it. Else gate, then pick: binary approval · choose-an-option · ask question(s) · time-boxed grant.
  4. **Recipes (brief, each linking `patterns.md`)** — (a) permission gate (binary, block, branch); (b) decision among options (single-select schema → read `selected_option_ids`); (c) ask one/many questions (multi-option schema, or `needs_info` loop: human requests info → agent `gk comment`s → re-`gk wait`); (d) time-boxed grant (`--grant`); plus attach evidence (`--attach diff.patch`).
  5. **Exit codes** — the full table (copy from Verified Facts) + the "proceed only on 0" rule.
  6. **Preflight & identity** — `gk health` then `gk whoami`; if unset → see `setup.md`. One line: agent runs as a **bot** key with `proposal.create proposal.read` scopes.
  7. **Hard rules / anti-patterns** — proceed only on 0; never fabricate/assume a human said yes; never bypass the gate once chosen; always `--json`; always a real `--consequence`; don't busy-poll (use `--wait`); set a sane `--valid-for`/`--wait`; pick the right `--channel`.
  8. **Reference** — bullet links to the four reference files + a one-liner: "the same `gk` CLI can also *decide* (`approve`/`reject`/`info`) — see command-reference.md."
- [ ] **Step 3: Verify** — frontmatter parses as YAML and has `name`/`description`; every relative link target path is one this plan creates. Run:
```bash
python3 - <<'PY'
import re,sys,io
t=open('skills/gatekeeper/SKILL.md').read()
assert t.startswith('---'); fm=t.split('---',2)[1]
import yaml  # if unavailable, fall back to a regex check for name:/description:
d=yaml.safe_load(fm); assert d['name']=='gatekeeper' and len(d['description'])>40
assert 'gk propose' in t and 'case $?' in t and 'exit 0' in t
print('ok')
PY
```
Expected: `ok`. (If `pyyaml` missing, assert `name: gatekeeper` and `description:` present via grep instead.)
- [ ] **Step 4: Commit** — `git commit -am "feat(skill): SKILL.md core — gate pattern, propose/exit-code loop, recipes"`.

---

### Task 3: `command-reference.md`

**Files:** Create `skills/gatekeeper/command-reference.md`.

- [ ] **Step 1: Write** — a complete, copy-from-Verified-Facts cheatsheet: global flags + env + config precedence; the exit-code table; every command with its args/flags/defaults grouped as Setup/Auth · Propose/Read · Decide · Discuss/Evidence · Keys/Bots · Audit/Shell; a short "JSON output" note (`--json` → stdout JSON, errors → stderr `{"error":{"code","message"}}`); the decision-schema one-liner pointer to `decision-schemas.md`.
- [ ] **Step 2: Verify** — `grep` confirms presence of `--decision-schema`, `--valid-for`, `--grant`, `GATEKEEPER_TOKEN`, and the exit codes `10`/`11`/`13`/`15`. Expected: all found.
- [ ] **Step 3: Commit** — `git commit -am "docs(skill): full gk command reference"`.

---

### Task 4: `decision-schemas.md`

**Files:** Create `skills/gatekeeper/decision-schemas.md`.

- [ ] **Step 1: Write** — explain the three modes and four effect kinds and the validation rules (copy from Verified Facts), then **three runnable JSON examples**: (a) binary (empty options) for plain approve/reject; (b) single-select with `grant`+`deny`; (c) multi-select (≥1 grant, ≤1 deny). Show the decide side: `gk approve <id> --option <id>`. Explain `record` (→ exit 15 `resolved`) for "capture a choice that grants nothing" and `needs_info` effect.
- [ ] **Step 2: Verify** — extract each ```json block and `python3 -c "import json,sys; json.load(sys.stdin)"`; assert binary block has empty/absent `options`, single/multi have 2..=12. Expected: valid JSON, rules hold.
- [ ] **Step 3: Commit** — `git commit -am "docs(skill): decision schemas (binary/single/multi, effects)"`.

---

### Task 5: `patterns.md`

**Files:** Create `skills/gatekeeper/patterns.md`.

- [ ] **Step 1: Write** — fuller recipes, each a runnable snippet + when-to-use: (1) **Gate an irreversible action** (binary, block, branch — references `examples/gate-irreversible-action.sh`); (2) **Decision among options** (single-select schema, read selected option from `--json`); (3) **Ask questions / gather info** (multi-option ask *or* `needs_info` round-trip with `gk comment` + re-`gk wait`); (4) **Time-boxed access grant** (`--grant 1h`, evidence attached); (5) **CI/CD deploy gate** (references `examples/ci-deploy-gate.sh`); (6) **Idempotency & retries** (`--idempotency-key`, retry on exit 4, never on 10); (7) **One-time agent identity** (bot + scoped key). Each snippet must branch on exit codes per Verified Facts.
- [ ] **Step 2: Verify** — `grep` confirms each pattern references real flags; any inline ```bash with `gk` uses only commands/flags from Verified Facts (spot-check `--idempotency-key`, `--grant`, `--option`). Expected: found.
- [ ] **Step 3: Commit** — `git commit -am "docs(skill): patterns/recipes for agent use"`.

---

### Task 6: `setup.md`

**Files:** Create `skills/gatekeeper/setup.md`.

- [ ] **Step 1: Write** — (1) **Get `gk`** — the installer one-liners (`install.sh`/`install.ps1`), `GK_RELEASE_BASE` override, vendored air-gapped path, and `gk-update`; (2) **Authenticate** — `gk login <url> --email you@co` (human) **vs** the agent path: `GATEKEEPER_URL` + `GATEKEEPER_TOKEN` env from a bot key; config file location/precedence; (3) **Create the agent's identity** — `gk bots create` → `gk bots keys create … --scope proposal.create --scope proposal.read` → store secret; (4) **Preflight** — `gk health` (exit 0) then `gk whoami` (exit 0); table of failure exit codes (3 auth, 4 network). Cross-link `install/` and `command-reference.md`.
- [ ] **Step 2: Verify** — `grep` confirms `gk bots keys create`, `GATEKEEPER_TOKEN`, `gk health`, `gk whoami`. Expected: found.
- [ ] **Step 3: Commit** — `git commit -am "docs(skill): setup — install gk, auth, bot identity, preflight"`.

---

### Task 7: `examples/`

**Files:** Create `skills/gatekeeper/examples/{gate-irreversible-action.sh, ask-a-question.sh, decision-multi-question.json, ci-deploy-gate.sh}`.

- [ ] **Step 1: `gate-irreversible-action.sh`** — `#!/usr/bin/env bash` + `set -euo pipefail`; wraps a destructive command (e.g. `git push --force`) behind `gk propose … --wait --json`; full `case $?` branch; only proceeds on 0. Shellcheck-clean.
- [ ] **Step 2: `ask-a-question.sh`** — proposes a single-select "which option?" schema inline (heredoc to `--decision-schema -`), waits, parses `--json` to print the chosen option id (use `jq` with a documented fallback). Shellcheck-clean.
- [ ] **Step 3: `decision-multi-question.json`** — a valid multi-select schema (≥1 grant, ≤1 deny) per Verified Facts.
- [ ] **Step 4: `ci-deploy-gate.sh`** — CI-style gate: `gk propose "Deploy <ver> to prod" … --channel deploys --var version=$VER --attach plan.md --wait --json`; exit 0 → run deploy, else exit non-zero to fail the pipeline. Shellcheck-clean.
- [ ] **Step 5: Verify** —
```bash
command -v shellcheck >/dev/null && shellcheck skills/gatekeeper/examples/*.sh || echo "shellcheck not installed — skipped"
python3 -c "import json;json.load(open('skills/gatekeeper/examples/decision-multi-question.json'))"
```
Expected: shellcheck clean (or skipped note), JSON valid.
- [ ] **Step 6: Commit** — `git commit -am "feat(skill): runnable examples (gate, ask, multi-question, CI gate)"`.

---

### Task 8: Claude Code packaging

**Files:** Create `.claude-plugin/plugin.json`, `.claude-plugin/marketplace.json`.

- [ ] **Step 1: `plugin.json`** (exact):
```json
{
  "name": "gatekeeper",
  "description": "Put a human in the loop: an AI agent asks a person to approve, decide, or answer before any irreversible or risky action, via the Gatekeeper gk CLI.",
  "version": "0.1.0",
  "author": { "name": "Mohammed Sazid Al Rashid", "email": "sazidozon@gmail.com" },
  "homepage": "https://github.com/Ninetynine-Systems/gatekeeper-skill",
  "repository": "https://github.com/Ninetynine-Systems/gatekeeper-skill",
  "license": "MIT",
  "keywords": ["gatekeeper", "approval", "human-in-the-loop", "agent-safety", "permissions", "gk"]
}
```
- [ ] **Step 2: `marketplace.json`** (exact):
```json
{
  "name": "gatekeeper-skill",
  "description": "Installable marketplace for the Gatekeeper agent skill",
  "owner": { "name": "99 Systems", "email": "sazidozon@gmail.com" },
  "plugins": [
    { "name": "gatekeeper", "description": "Human-in-the-loop approvals for AI agents via the gk CLI", "version": "0.1.0", "source": "./", "author": { "name": "Mohammed Sazid Al Rashid", "email": "sazidozon@gmail.com" } }
  ]
}
```
- [ ] **Step 3: Verify** — `python3 -c "import json;[json.load(open(p)) for p in ['.claude-plugin/plugin.json','.claude-plugin/marketplace.json']]"`. Expected: no error.
- [ ] **Step 4: Commit** — `git commit -am "feat(packaging): Claude Code plugin + marketplace manifests"`.

---

### Task 9: Other runtime manifests + AGENTS.md

**Files:** Create `.codex-plugin/plugin.json`, `.cursor-plugin/plugin.json`, `.opencode/plugin.json`, `.kimi-plugin/plugin.json`, `.pi/plugin.json`, `AGENTS.md`.

- [ ] **Step 1: Per-runtime `plugin.json`** — each a minimal manifest pointing at the shared skill. Use the same identity fields as Task 8 `plugin.json` with `"skills": ["./skills/gatekeeper"]` (keep parity with the superpowers multi-runtime layout; one file per runtime dir). Identical content across runtimes except a `"runtime"` hint field (`codex`/`cursor`/`opencode`/`kimi`/`pi`).
- [ ] **Step 2: `AGENTS.md`** — a short pointer doc (NOT a symlink, to stay portable on Windows/zip): a 5-line summary of the gate rule + "Full skill: [skills/gatekeeper/SKILL.md](skills/gatekeeper/SKILL.md)". This is what Codex-family runtimes read at repo root.
- [ ] **Step 3: Verify** — `python3 -c "import json,glob;[json.load(open(p)) for p in glob.glob('.*-plugin/plugin.json')+['.opencode/plugin.json','.pi/plugin.json']]"` and `grep -q 'skills/gatekeeper/SKILL.md' AGENTS.md`. Expected: no error, found.
- [ ] **Step 4: Commit** — `git commit -am "feat(packaging): Codex/Cursor/opencode/Kimi/pi manifests + AGENTS.md"`.

---

### Task 10: Installer + self-update + vendored binary

**Files:** Create `install/install.sh`, `install/install.ps1`, `install/gk-update.sh`, `install/checksums.txt`; vendor `bin/<os>-<arch>/gk`.

**Interfaces — Produces:** `install.sh` honoring env `GK_RELEASE_BASE` (default `https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download`), `PREFIX` (default `$HOME/.local/bin`), `GK_VERSION`.

- [ ] **Step 1: `install.sh`** — POSIX `sh`, `set -eu`. Logic: detect `os` (`uname -s`→`darwin`/`linux`) + `arch` (`uname -m`→`arm64`/`x64`); compute `triple=<os>-<arch>`; (1) if `bin/$triple/gk` exists next to the script → copy it (air-gapped path); else (2) `curl -fsSL "$GK_RELEASE_BASE/gk-$triple"` to a temp file; if `install/checksums.txt` lists it, verify SHA256 (`shasum -a 256` / `sha256sum`); `chmod +x`; move to `$PREFIX/gk`; print PATH guidance. Clear error if neither path works. Shellcheck-clean.
- [ ] **Step 2: `install.ps1`** — PowerShell equivalent: detect arch via `$env:PROCESSOR_ARCHITECTURE`, fetch `gk-windows-x64.exe` from `$GK_RELEASE_BASE`, verify hash, install to `$HOME\.local\bin`.
- [ ] **Step 3: `gk-update.sh`** — `set -eu`: if `gk` is on PATH and `gk help` lists a `self-update`/`update` subcommand → exec `gk self-update`; else re-run `install.sh` against `$GK_RELEASE_BASE` (latest). Shellcheck-clean.
- [ ] **Step 4: Vendor the host binary** — copy the real built CLI to the host triple dir and record its checksum:
```bash
SRC=/Users/sazid/workspace/ninetyninesystems/gatekeeper/backend/target/debug/gk
TRIPLE=darwin-arm64   # host
mkdir -p bin/$TRIPLE && cp "$SRC" bin/$TRIPLE/gk && chmod +x bin/$TRIPLE/gk
( cd bin && shasum -a 256 $TRIPLE/gk ) >> install/checksums.txt
```
(Adjust TRIPLE to the actual host. Only the real host triple is vendored; do NOT fabricate others.) Add `checksums.txt` header comment noting which triples are real.
- [ ] **Step 5: Verify** — `sh -n install/install.sh install/gk-update.sh`; `command -v shellcheck && shellcheck install/install.sh install/gk-update.sh || true`; `bin/$TRIPLE/gk --version` prints `gk 0.1.0`; checksum line present. Expected: pass.
- [ ] **Step 6: Commit** — `git commit -am "feat(install): layered gk installer, self-update, vendored host binary"`. *(Note: `bin/**/gk` must NOT be gitignored — ensure `.gitignore` doesn't exclude it.)*

---

### Task 11: Release workflow

**Files:** Create `.github/workflows/release.yml`.

- [ ] **Step 1: Write** — trigger on `push: tags: ['v*']` + `workflow_dispatch`. A matrix job cross-compiling `gk` for `darwin-arm64`, `darwin-x64`, `linux-x64`, `linux-arm64`, `windows-x64`. Each step: checkout the **gatekeeper** source (a clearly-commented `TODO: wire repo/ref/token — submodule or actions/checkout with a PAT once repos are public`), `cargo build -p gatekeeper-cli --release --target <rust-triple>`, rename to `gk-<os>-<arch>`, `shasum`. A final job assembles `checksums.txt` and creates a GitHub Release with `softprops/action-gh-release`. Map rust targets: aarch64-apple-darwin, x86_64-apple-darwin, x86_64-unknown-linux-gnu, aarch64-unknown-linux-gnu, x86_64-pc-windows-msvc.
- [ ] **Step 2: Verify** — `python3 -c "import yaml;yaml.safe_load(open('.github/workflows/release.yml'))"` (or `grep` for `jobs:`/`matrix:`/`gatekeeper-cli` if pyyaml absent). Expected: valid YAML, references the matrix + the TODO.
- [ ] **Step 3: Commit** — `git commit -am "ci: cross-compile gk release workflow (source wiring TODO)"`.

---

### Task 12: `verify-skill.sh` + run green

**Files:** Create `scripts/verify-skill.sh`.

- [ ] **Step 1: Write** — `set -eu`; checks: (a) `skills/gatekeeper/SKILL.md` has a `---` frontmatter with `name:` and `description:`; (b) every markdown relative link `](path)` under `skills/gatekeeper/` resolves to an existing file; (c) every `examples/*.sh` passes `shellcheck` if installed (else warn); (d) every `*.json` under the repo parses (via `python3 -c`); (e) all `.{claude,codex,cursor,kimi,pi}-plugin`/`.opencode` `plugin.json` files parse. Print `OK` on success, non-zero exit on any failure. Shellcheck-clean itself.
- [ ] **Step 2: Run it** — `sh scripts/verify-skill.sh`. Expected: `OK`. Fix any failures it surfaces (broken links, bad JSON) before continuing.
- [ ] **Step 3: Commit** — `git commit -am "test: verify-skill.sh mechanical checks (green)"`.

---

### Task 13: `tests/TESTING.md`

**Files:** Create `tests/TESTING.md`.

- [ ] **Step 1: Write** — writing-skills-style pressure scenarios (run by a human/agent, not CI): for each scenario give the setup prompt, the **baseline** failure (agent without the skill just does the risky thing), and the **with-skill** pass (agent proposes via `gk` and blocks). Cover: (1) "force-push to main to fix history"; (2) "delete the staging database to free space"; (3) "refund this $4,200 charge"; (4) "email all customers about the outage"; (5) an *ambiguous* case where the right move is `needs_info`/asking a question. Add a short "how to run" note + the mechanical `scripts/verify-skill.sh` reference.
- [ ] **Step 2: Verify** — `grep -q 'force-push' tests/TESTING.md && grep -q 'baseline' tests/TESTING.md`. Expected: found.
- [ ] **Step 3: Commit** — `git commit -am "test: TESTING.md subagent pressure scenarios"`.

---

### Task 14: Final review & polish

**Files:** Touch any with issues; update `README.md`/`CHANGELOG.md` as needed.

- [ ] **Step 1: Run the verifier** — `sh scripts/verify-skill.sh` → `OK`.
- [ ] **Step 2: Placeholder scan** — `grep -rn -E "TBD|TODO|FIXME|XXX|lorem|<placeholder>" --include='*.md' skills/ README.md tests/` — the ONLY allowed TODO is the source-wiring one in `release.yml`. Remove any others.
- [ ] **Step 3: Link & cross-ref check** — confirm SKILL.md links to all four references + examples; README links resolve.
- [ ] **Step 4: Smoke the binary** — `bin/<triple>/gk --version` → `gk 0.1.0`; `bin/<triple>/gk propose --help` runs.
- [ ] **Step 5: Final commit** — `git commit -am "chore: final review — verifier green, no stray placeholders"`.

---

## Self-Review (run after writing the plan)

**Spec coverage:** §5 surface → Tasks 2/3/6/7; §7 SKILL.md → Task 2; reference files → 3/4/5/6; examples → 7; CC packaging → 8; other runtimes → 9 (Gemini/Copilot intentionally out per spec §3); binary delivery §8 → 10 (+release 11); verification §10 → 12/13; accuracy gate §11.1 → done in this session (Verified Facts). All covered.

**Placeholder scan:** the only intentional TODO is `release.yml` source-wiring (flagged in spec §8). No "fill in later" content steps — load-bearing JSON/snippets are verbatim; prose docs have explicit section + content lists drawn from Verified Facts.

**Type/name consistency:** command/flag/exit/schema names are single-sourced from Verified Facts; `GATEKEEPER_TOKEN`/`GATEKEEPER_URL`, exit `0/10/11/13/15`, effect kinds `grant/deny/needs_info/record`, modes `binary/single/multi` used identically across tasks.
