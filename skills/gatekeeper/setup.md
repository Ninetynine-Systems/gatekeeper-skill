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

## 2. Give the agent its own bot and key (a person does this)

Nobody can answer an ask made with their own account. If the agent uses *your*
key, *you* cannot approve what it asks. So give the agent a bot. Sign in as
yourself, as a workspace owner or admin:

```bash
gk login --url https://app.gatekeeper.now --workspace <workspace-slug> --join-code
gk bots create --name "My agent"                 # prints the bot ID first
gk keys create --bot <bot_id> --name my-agent    # prints the key once: gk_...
```

`--join-code` matters: `gk` prints a link and a code to approve in the browser.
A plain `gk login` cannot create keys.

The key works as the bot. A new bot has the **Requester** role: it can open asks
and read, comment and attach files. A bot can never answer an ask, so the agent
cannot approve itself. To replace a key, create a new one, then run
`gk keys list --bot <bot_id>` and `gk keys revoke <key_id> --bot <bot_id>`.

**Can you approve your own bot's asks?** In the General channel of a new
workspace, yes. In other channels, not until someone turns on "Allow bot owners
to answer their own bot's asks" in that channel's settings. Otherwise another
person must answer. The bot must also be a member of a channel to ask there.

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
| `requesters cannot answer their own ask` | The agent uses your account, or it is your bot and the channel does not let bot owners answer; see step 2 |
| `caller is not a member of this channel` | Add the bot to that channel, or leave out `--channel` |
| `channel not found` | Run `gk channels list`, or leave out `--channel` |

## Without installing anything: MCP

Agents that support MCP over HTTP can connect straight to the server and use its
`ask`, `wait_answer`, `comment`, `get_ask` and `list_asks` tools:

```bash
claude mcp add --transport http gatekeeper \
  https://app.gatekeeper.now/mcp
```

The first use opens a browser, where a person signs in and picks a workspace. The
agent then works as its own bot, owned by that person. The person can approve its
asks if the channel lets bot owners answer. To work as the bot from step 2
instead, use `gk mcp` as a local command with the variables from step 3.
