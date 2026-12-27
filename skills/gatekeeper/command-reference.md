# `gk` command reference

The commands an agent needs, for `gk` 1.0. Run `gk help` for the full list and
`gk <command> --help` for every flag. Flags may come before or after the ask ID.

## Connection

| Flag | Variable | Meaning |
|------|----------|---------|
| `--url` | `GATEKEEPER_URL` | Server URL (required) |
| `--workspace` | `GATEKEEPER_WORKSPACE` | Workspace slug (required) |
| `--token` | `GATEKEEPER_TOKEN` | API key (required). Prefer the variable: flags are visible in the process list |
| `--json` | | Print JSON on stdout. Errors are plain text on stderr |

Flags win over variables, and variables win over `~/.config/gatekeeper/config.json`
(or the path in `GATEKEEPER_CONFIG`).

## `gk ask`

Opens an ask. With `--wait`, blocks until a human answers.

| Flag | Default | Meaning |
|------|---------|---------|
| `--title` | | What you want to do (required) |
| `--context` | | Background for the approver, in Markdown |
| `--consequence` | | What happens if approved |
| `--channel` | `general` | Channel slug. An Approval Rule can send the ask elsewhere |
| `--attach` | | File to upload as evidence (repeatable) |
| `--wait` | off | Wait for the answer and exit with its code |
| `--timeout` | `5m` | How long to wait. The ask stays open afterwards |
| `--expires` | the channel's limit | Seconds until the ask itself expires; cannot be longer than the channel allows |
| `--idempotency-key` | random | Same key and same content return the same ask instead of a new one |
| `--follows` | | ID of an earlier ask; links the two in a chain |
| `--kind`, `--question`, `--options`, `--questions-file` | yes or no | See [questions.md](questions.md) |

Files are uploaded after the ask is created. If an upload fails, `gk` exits `1`
but the ask exists; cancel it or continue with `gk attach`.

## Follow an ask

| Command | What it does |
|---------|--------------|
| `gk wait <ask_id> --timeout 15m` | Wait for an answer; same exit codes as `gk ask --wait` |
| `gk show <ask_id> --json` | Show status, answers and comments. Exits `0` for any status |
| `gk reply <ask_id> --body "..."` | Answer the human's question; the ask becomes open again |
| `gk comment <ask_id> --body "..."` | Add a comment; the status does not change |
| `gk attach <ask_id> <file>...` | Add evidence |
| `gk nudge <ask_id>` | Remind the approvers, at most once every 15 minutes |
| `gk cancel <ask_id>` | Withdraw your ask |
| `gk list --queue asked_by_you --status open` | List your open asks |
| `gk counts --json` | Count asks; a good connection check |
| `gk channels list` | List the channels you can see |

`gk mcp` runs a local MCP server with the same tools as the server's MCP address.

## Commands for people

`gk answer <ask_id> --option approve` (or `--option reject`) answers an ask with
one question. `gk ask-back <ask_id> --body "..."` asks the requester for more
information. A bot cannot use either. Most people use the web app.

| Command | Use |
|---------|-----|
| `gk bots create --name "My agent"` | Create a bot for an agent |
| `gk bots list` | List bots and their IDs |
| `gk keys create --bot <bot_id> --name my-agent` | Make a key that works as the bot |
| `gk keys list --bot <bot_id>` | List the bot's keys |
| `gk keys revoke <key_id> --bot <bot_id>` | Stop a key |

## Exit codes

| Code | Meaning |
|----:|---------|
| 0 | Success. From `gk ask --wait` and `gk wait`: approved or answered |
| 1 | Network, sign-in, permission or server error |
| 2 | Wrong flags or arguments |
| 10 | Rejected |
| 11 | Expired |
| 12 | Cancelled |
| 13 | Needs info |
| 14 | Still open when `--timeout` ended |
