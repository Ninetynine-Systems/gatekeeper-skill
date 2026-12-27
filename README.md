# Gatekeeper Skill

Put a human in the loop. **Gatekeeper** is an installable agent skill that teaches
an AI agent to gate the irreversible parts of its work and let it run free on the
reversible work. When the agent hits a force-push, a production deploy, a refund, a
data deletion, or any consequential action, it opens an **ask** through the
`gk` CLI, waits for a human's answer, and proceeds **only when a person
approves**. The process exit code is the verdict.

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

Linux or macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh | sh
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.ps1 | iex
```

The installer verifies the download's SHA-256. Run it again to update. To pin a
version, use a mirror, or install offline, see [setup](skills/gatekeeper/setup.md#1-install-gk).

## Quickstart

Give the agent its own bot and key
([how](skills/gatekeeper/setup.md#2-give-the-agent-its-own-bot-and-key-a-person-does-this)),
then gate one action:

```sh
export GATEKEEPER_URL=https://app.gatekeeper.now
export GATEKEEPER_WORKSPACE=<workspace-slug>
export GATEKEEPER_TOKEN=gk_...

gk ask --title "Force-push main" \
  --context "Rewrite history to drop a leaked secret" \
  --consequence "main is rewritten; collaborators must re-clone" \
  --wait --timeout 15m --json
case $? in
  0)  echo "approved: proceed" ;;
  10) echo "rejected: do NOT proceed" ;;
  11) echo "expired: no human answered in time" ;;
  13) echo "needs info: gk reply, then gk wait" ;;
  14) echo "still open: gk wait again, or stop" ;;
  *)  echo "error: read stderr, do NOT proceed" ;;
esac
```

**The rule the skill teaches:** proceed **only on exit `0` from `gk ask --wait` or
`gk wait`**. Without `--wait`, exit `0` only means the ask was created.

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

## Ready-made gates

- [GitHub Action](integrations/github-action/README.md): a workflow waits until a person approves
- [SSH and sudo](integrations/ssh-sudo/README.md): a login or a `sudo` command on Linux waits until a person approves

## Learn more

- [Skill instructions](skills/gatekeeper/SKILL.md) — when to gate, and the ask/exit-code loop
- [Setup](skills/gatekeeper/setup.md) — install `gk`, give the agent an account, connect over MCP
- [Command reference](skills/gatekeeper/command-reference.md) — the `gk` commands an agent needs
- [Questions](skills/gatekeeper/questions.md) — choices, written answers, several questions
- [Patterns](skills/gatekeeper/patterns.md) — recipes for agent use

## License

MIT © 2026 99 Systems. See [LICENSE](LICENSE).
