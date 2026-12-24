# Setup

Do this once. Step 2 needs a person; an agent can do the rest.

## 1. Install `gk`

Linux or macOS:

```bash
curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh | sh
export PATH="$HOME/.local/bin:$PATH"
gk version
```

Windows (PowerShell):

```powershell
irm https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.ps1 | iex
```

The installer checks the SHA-256 of the download and installs nothing if it does
not match. Run it again to update.

| Variable | Meaning | Default |
|----------|---------|---------|
| `GK_VERSION` | Release tag to install, such as `gk-v1.0.0` | latest |
| `GK_RELEASE_BASE` | Folder URL that holds the `gk-<os>-<arch>` file and `SHA256SUMS` | GitHub Releases |
| `PREFIX` | Install directory | `$HOME/.local/bin` |

**Offline machine:** download those two files on another computer, copy them over
together with `install.sh`, and run
`GK_RELEASE_BASE=file:///path/to/folder sh install.sh`. On Windows, set
`GK_RELEASE_BASE` to the folder path.

## 2. Give the agent its own account (a person does this)

Nobody can answer an ask made with their own account. If the agent uses *your*
key, *you* cannot approve what it asks. So give the agent its own account:

1. In the Gatekeeper web app, open **Workspace settings → Members & bots** and
   invite an email address for the agent, with the role **Requester**.
2. Accept the invitation as the agent.
3. Signed in as the agent, open **Settings → API keys**, create a key, and copy
   it. It is shown once.

A Requester can open asks and read, comment and attach files. It can never
answer an ask, so the agent cannot approve itself.

A **bot** entry in the same settings page has no way to get a key yet, so it
cannot be used here.

## 3. Connect

Set these in the agent's environment. Keep the key in a secret store. Never
commit it or print it.

```bash
export GATEKEEPER_URL=https://app.gatekeeper.now
export GATEKEEPER_WORKSPACE=<workspace-slug>
export GATEKEEPER_TOKEN=gk_...
```

The workspace slug is the part after `/w/` in the web app's address. If you host
Gatekeeper yourself, use your own server URL.

Flags (`--url`, `--workspace`, `--token`) win over these variables, and the
variables win over the config file, `~/.config/gatekeeper/config.json`.

**People** can sign in with a browser instead:
`gk login --url https://app.gatekeeper.now --workspace <workspace-slug>`.

## 4. Check that it works

```bash
gk counts --json                                        # exit 0: server and key are fine
gk ask --title "Test ask from my agent" \
  --consequence "Nothing happens. This is a test." \
  --wait --timeout 5m                                   # approve it in the web app: exit 0
```

| Problem | Fix |
|---------|-----|
| `authentication required` or `unauthenticated` | Set `GATEKEEPER_TOKEN`, or create a new key |
| `server URL is required`, `workspace slug is required` | Set `GATEKEEPER_URL` and `GATEKEEPER_WORKSPACE` |
| `forbidden` | The role or key does not allow this command |
| `requesters cannot answer their own ask` | The agent uses your account; go back to step 2 |
| `channel not found` | Run `gk channels list`, or leave out `--channel` |

## Without installing anything: MCP

Agents that support MCP over HTTP can connect straight to the server and use its
`ask`, `wait_answer`, `comment`, `get_ask` and `list_asks` tools:

```bash
claude mcp add --transport http gatekeeper \
  https://app.gatekeeper.now/v1/w/<workspace-slug>/mcp
```

The first use opens a browser. Sign in **as the agent's account**, for the reason
in step 2. For clients that run a local command, use `gk mcp`.
