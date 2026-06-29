# Gatekeeper Skill

Put a human in the loop. **Gatekeeper** is an installable agent skill that teaches
an AI agent to gate the irreversible parts of its work and let it run free on the
reversible work. When the agent hits a force-push, a production deploy, a refund, a
data deletion, or any consequential action, it opens a **Proposal** through the
`gk` CLI, blocks on a human's **Decision**, and proceeds **only when a person
approves** — the process exit code is the verdict.

## Install the skill

### Claude Code

```text
/plugin marketplace add Ninetynine-Systems/gatekeeper-skill
/plugin install gatekeeper
```

### Any other runtime (manual copy)

Copy the portable skill into your runtime's skills directory:

```sh
cp -r skills/gatekeeper ~/.agents/skills/gatekeeper
```

`~/.agents/skills/` is the shared alias read by Codex, Cursor, opencode, Kimi, pi,
Gemini, and Copilot. Per-runtime manifests in this repo
(`.codex-plugin/`, `.cursor-plugin/`, `.opencode/`, `.kimi-plugin/`, `.pi/`) point
at the same `skills/gatekeeper/` so there is one source of truth.

## Install the `gk` CLI

The skill drives the `gk` binary. Install it with the layered installer:

```sh
curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh | sh
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.ps1 | iex
```

- **Custom release host:** set `GK_RELEASE_BASE` to point the installer at your own
  mirror (default: the GitHub Releases `latest/download` URL).
- **Air-gapped:** if a vendored binary exists at `bin/<os>-<arch>/gk` next to the
  installer, it is copied directly with no network access — no download needed.
- **Update later:** run `install/gk-update.sh` (uses `gk self-update` when available,
  otherwise re-runs the installer against the latest release).

## 60-second quickstart

Authenticate the agent as a scoped bot, then gate one action:

```sh
export GATEKEEPER_URL=https://app.gatekeeper.now
export GATEKEEPER_TOKEN=<bot-key>      # from: gk bots keys create ...

gk propose "Force-push main" "Rewrite history to drop a leaked secret" \
  --consequence "main is rewritten; collaborators must re-clone" \
  --channel deploys \
  --wait --json
case $? in
  0)  echo "approved → proceed" ;;                 # exit 0
  10) echo "rejected → do NOT proceed" ;;          # exit 10
  11) echo "timed out → no human answered" ;;      # exit 11
  13) echo "needs info → answer & re-propose" ;;   # exit 13
  3)  echo "auth error → check GATEKEEPER_TOKEN" ;; # exit 3
  4)  echo "network error → retry" ;;              # exit 4
  *)  echo "unexpected ($?) → stop and surface" ;;
esac
```

**The hard rule the skill teaches:** proceed **only on exit `0`**. Every other code
is handled (stop / retry / answer) — never ignored.

## Supported runtimes

| Runtime     | Install path                                          |
|-------------|-------------------------------------------------------|
| Claude Code | `/plugin marketplace add` + `/plugin install`         |
| Codex       | `.codex-plugin/plugin.json` → `skills/gatekeeper/`    |
| Cursor      | `.cursor-plugin/plugin.json` → `skills/gatekeeper/`   |
| opencode    | `.opencode/plugin.json` → `skills/gatekeeper/`        |
| Kimi        | `.kimi-plugin/plugin.json` → `skills/gatekeeper/`     |
| pi          | `.pi/plugin.json` → `skills/gatekeeper/`              |
| Codex/Gemini/Copilot | manual copy into `~/.agents/skills/`         |

## Learn more

- [Skill instructions](skills/gatekeeper/SKILL.md) — the gate pattern and the propose/exit-code loop
- [Command reference](skills/gatekeeper/command-reference.md) — every `gk` command, flag, and exit code
- [Decision schemas](skills/gatekeeper/decision-schemas.md) — binary / single / multi decisions
- [Patterns](skills/gatekeeper/patterns.md) — recipes for agent use
- [Setup](skills/gatekeeper/setup.md) — install `gk`, authenticate, create a bot identity

## License

MIT © 2026 99 Systems. See [LICENSE](LICENSE).
