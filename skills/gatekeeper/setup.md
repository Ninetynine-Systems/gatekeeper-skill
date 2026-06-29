# Setup

Get the `gk` CLI, authenticate, give your agent its own identity, and run a
preflight check. Do this once; after that, gate the irreversible parts and let
the agent run free on the reversible work.

For the full command surface, see [command-reference.md](command-reference.md).

---

## 1. Get `gk`

`gk` is a single static binary. The repo ships a layered installer under
[`install/`](../../install/): it uses a vendored binary if one sits next to the
script (air-gapped), otherwise it fetches the right build from GitHub Releases.

### macOS / Linux

```bash
curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh | sh
```

### Windows (PowerShell)

```powershell
irm https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.ps1 | iex
```

The installer drops `gk` in `$HOME/.local/bin` (override with `PREFIX`). Add
that directory to your `PATH` if it isn't already, then confirm:

```bash
gk --version   # -> gk 0.1.0
```

### Pin a release base or version

Both installers honor environment overrides:

- `GK_RELEASE_BASE` — where to fetch builds from. Default:
  `https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download`.
  Point it at an internal mirror to avoid reaching GitHub.
- `GK_VERSION` — fetch a specific tagged build instead of `latest`.
- `PREFIX` — install directory (default `$HOME/.local/bin`).

```bash
GK_RELEASE_BASE=https://mirror.internal/gk PREFIX=/usr/local/bin \
  sh install/install.sh
```

### Air-gapped install

The installer first looks for a vendored binary at `bin/<os>-<arch>/gk`
alongside itself (e.g. `bin/darwin-arm64/gk`, `bin/linux-x64/gk`). If present,
it copies that and never touches the network. To install fully offline, clone or
copy the repo (which carries the vendored binary for its host triple) and run:

```bash
sh install/install.sh
```

Checksums for vendored builds are recorded in `install/checksums.txt`.

### Updating

Use [`install/gk-update.sh`](../../install/gk-update.sh). If your `gk` exposes a
native self-update subcommand it defers to that; otherwise it re-runs the
installer against `GK_RELEASE_BASE` to pull the latest build:

```bash
sh install/gk-update.sh
```

---

## 2. Authenticate

`gk` resolves connection settings with this precedence — **flags > env > config
file**:

| Setting | Flag | Env var | Default |
|---------|------|---------|---------|
| Server URL | `--url <URL>` | `GATEKEEPER_URL` | `https://app.gatekeeper.now` |
| API token | `--token <TOKEN>` | `GATEKEEPER_TOKEN` | _(none)_ |

The config file lives at `~/.config/gatekeeper/config.toml` (or
`$XDG_CONFIG_HOME/gatekeeper/config.toml`) and is written mode `0600`. `gk login`
populates it.

### Humans: interactive login

A person logs in once and lets `gk` persist the session to the config file:

```bash
gk login https://app.gatekeeper.now --email you@company.com
```

(Use `gk logout` to clear it.)

### Agents: environment, not interactive login

An agent does **not** run `gk login`. It authenticates non-interactively by
reading a bot key from the environment. Set both variables in the agent's
runtime:

```bash
export GATEKEEPER_URL=https://app.gatekeeper.now
export GATEKEEPER_TOKEN=gk_...          # the bot key secret from step 3
```

Keep the token in your runtime's secret store. Never commit it, never print it,
and never bake it into the skill.

---

## 3. Create the agent's identity

Give the agent its own **bot** account and a **scoped key**, rather than reusing
a human's credentials. This keeps the ledger honest about who proposed what and
limits what a leaked key can do.

A human admin runs these once:

```bash
# 1. Create the bot account; note the bot id it prints.
gk bots create "deploy-agent"

# 2. Mint a key scoped to exactly what a requester needs.
gk bots keys create <bot-id> agent-key \
  --scope proposal.create \
  --scope proposal.read
```

The second command prints the key secret **once** — capture it immediately and
store it as `GATEKEEPER_TOKEN` for the agent (step 2). If you lose it, mint a new
one and revoke the old.

Scope notes:

- `proposal.create` + `proposal.read` is the minimum for a requester agent: it
  can open proposals and read their verdicts, nothing more.
- Add `comment.create` and/or `artifact.create` if the agent attaches evidence
  or answers `needs_info` rounds.
- Never give an agent `--scope '*'` (admin). A requester does not need to decide.

**Separation of duties (defense in depth).** The scope above is layer one: a key
without an approve scope structurally *cannot* decide, so the agent can never sign
off on its own ask. For layer two, enable the channel's
`require_separation_of_duties` so the server rejects any approval by the same actor
that raised the Proposal — even an approve-capable human. Together they guarantee
the property the gate exists for: a *different* party decides.

Manage identities with: `gk bots ls`, `gk bots disable <id>` / `gk bots enable
<id>`, `gk bots keys ls <bot>`, and `gk bots keys revoke <bot> <key-id>`. See
[command-reference.md](command-reference.md) for the full set.

---

## 4. Preflight

Before the agent proposes anything, run two zero-cost checks. Both must exit `0`.

```bash
gk health    # server reachable & healthy?   exit 0 = ok
gk whoami     # token valid, identity correct? exit 0 = ok
```

`gk whoami` should report the bot identity from step 3 — confirm the agent is
acting as the bot, not as a human or an over-scoped admin key.

If either fails, read the exit code instead of guessing:

| Exit | Name | Meaning | Fix |
|----:|------|---------|-----|
| 0 | Ok | reachable / authenticated | proceed |
| 3 | Config | auth/config: no token, or `401`/`403` | check `GATEKEEPER_TOKEN`; re-mint or re-scope the bot key (step 3) |
| 4 | Network | unreachable or `5xx` | check `GATEKEEPER_URL` and connectivity; retry with backoff |

Wire the preflight into the agent's startup so a misconfigured token surfaces
immediately rather than at the moment of a high-stakes propose:

```bash
gk health || { echo "gatekeeper unreachable (exit $?)"; exit 1; }
gk whoami  || { echo "gatekeeper auth failed (exit $?)"; exit 1; }
```

Once both pass, the agent is ready to gate. See
[command-reference.md](command-reference.md) for `gk propose` and the full exit
code contract.
