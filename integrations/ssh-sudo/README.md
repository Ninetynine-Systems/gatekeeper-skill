# SSH / sudo approval gate (PAM)

Block an SSH login or `sudo` escalation until a [Gatekeeper](https://gatekeeper.now)
ask is approved. A `pam_exec.so` hook runs `gk ask --wait`; an approval
lets the session through, anything else denies it. Same shape as the
[GitHub Action gate](../github-action/README.md) — a thin shell wrapper around
the pure-Go `gk` binary, reusing its canonical exit codes.

This gate keeps no state: every login is a new ask, and nothing ends a session
later. It needs Linux with PAM, `bash` and `gk` 1.0.0 or newer.

## How it works

`pam_exec.so` invokes [`gatekeeper-pam.sh`](gatekeeper-pam.sh) during PAM's
**account** phase. The script opens an ask carrying the session context
(user, remote host, service, tty, host) and waits. `gk` exit `0` → the script
exits `0` → `PAM_SUCCESS` → access granted. Any other outcome (rejected `10`,
expired `11`, cancelled `12`, needs info `13`, pending `14`, or error `1`/`2`)
→ non-zero → access denied.

> **Why the account phase, not auth?** OpenSSH only runs the PAM *auth* stack for
> password / keyboard-interactive logins — for **publickey** auth it's skipped
> entirely. The *account* stack runs for every successful authentication when
> `UsePAM yes`, so an account-line gate is the one that actually fires on
> key-based SSH.

## Install

1. **Install `gk` on the host** (the gate never downloads during a login):

   ```bash
   curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh \
     | sudo env PREFIX=/usr/local/bin sh
   ```

2. **Install the gate script and config:**

   ```bash
   base=https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/integrations/ssh-sudo
   curl -fsSLO "$base/gatekeeper-pam.sh"
   curl -fsSLO "$base/gatekeeper-pam.env.example"
   sudo install -m 0755 gatekeeper-pam.sh /usr/local/bin/gatekeeper-pam.sh
   sudo install -d -m 0700 /etc/gatekeeper
   sudo install -m 0600 gatekeeper-pam.env.example /etc/gatekeeper/pam-gate.env
   sudo "${EDITOR:-vi}" /etc/gatekeeper/pam-gate.env   # set URL, workspace, and token
   ```

   The key belongs to a bot. A person makes both once, on their own computer:

   ```bash
   gk login --url https://gatekeeper.example.com --workspace ops --join-code
   gk channels create access
   gk bots create --name "SSH gate"            # prints the bot ID first
   gk keys create --bot <bot_id> --name ssh-gate \
     --scope ask.create --scope ask.read       # prints the key once
   ```

   Then add the bot to the `access` channel in the web app. Without that, every
   login is denied. The config file holds the key, so keep it `root:root` and
   `0600`. Your own bot's asks need another person's approval, unless the channel
   setting "Allow bot owners to answer their own bot's asks" is on.

3. **Wire it into PAM.** Append the line from [`examples/sshd`](examples/sshd) to
   `/etc/pam.d/sshd` (and/or [`examples/sudo`](examples/sudo) to `/etc/pam.d/sudo`):

   ```
   account    required    pam_exec.so quiet /usr/local/bin/gatekeeper-pam.sh /etc/gatekeeper/pam-gate.env
   ```

   For sudo, use the line in [`examples/sudo`](examples/sudo) as it is: it adds
   `seteuid` and its own config file, which sets `GATEKEEPER_REQUIRE_RHOST="0"`.
   Without that setting, sudo counts as a local console and is never gated.

   On Debian and Ubuntu, `sudo -i` reads `/etc/pam.d/sudo-i` instead, so gate that
   file too.

   Ensure `UsePAM yes` in `/etc/ssh/sshd_config`, then `sudo systemctl reload sshd`.

4. **Test from a second session** before closing your current one (see Lockout
   safety). Open an SSH connection; it should block until you approve the ask
   in Gatekeeper, then complete.

## Configuration

All settings live in the config file, which wins over the environment. Full
list with defaults is in [`gatekeeper-pam.env.example`](gatekeeper-pam.env.example).
The important ones:

| Var | Default | Meaning |
|---|---|---|
| `GATEKEEPER_URL` | — (required) | Gatekeeper base URL |
| `GATEKEEPER_WORKSPACE` | — (required) | Workspace slug (`/w/<slug>`) |
| `GATEKEEPER_TOKEN` | — (required) | Workspace API key |
| `GATEKEEPER_CHANNEL` | `access` | Channel approvers watch |
| `GATEKEEPER_WAIT` | `60s` | Decision wait (keep under `LoginGraceTime`) |
| `GATEKEEPER_FAIL_OPEN` | `0` | `1` = allow on Gatekeeper-side error (`exit 1`/`2`) |
| `GATEKEEPER_REQUIRE_RHOST` | `1` | `1` = never gate local console logins |
| `GATEKEEPER_GATE_USERS` | (all) | CSV allowlist; only these users are gated |
| `GATEKEEPER_SKIP_USERS` | (none) | CSV of always-bypass users |

## Lockout safety

A fail-closed SSH gate can lock you out of the box you need in order to fix
Gatekeeper. Protections, on by default:

- **Local console is never gated** (`GATEKEEPER_REQUIRE_RHOST=1`). Physical or
  console access is your break-glass path — keep it on.
- **Skip-list** (`GATEKEEPER_SKIP_USERS`) lets a named break-glass account always
  through.
- During rollout, keep a **second root session open** and test the gate from a
  fresh connection. If it misbehaves, the open session can revert the PAM line.
- `GATEKEEPER_FAIL_OPEN=1` trades strictness for availability if you'd rather a
  Gatekeeper outage not block logins.

- If the script cannot read its config file, it denies. `GATEKEEPER_FAIL_OPEN`
  does not change that, because the setting is in the file it cannot read.

Every ungated allow and every deny is logged to syslog (`authpriv`, tag
`gatekeeper-pam`) and stderr, so bypasses are auditable.

## Testing

[`test/pam_gate_test.sh`](test/pam_gate_test.sh) exercises the gate against a stub
`gk` (no network, PAM, or root) — filter logic, CLI flags, exit-code mapping,
fail-open, and the bypass paths. Run it with `bash test/pam_gate_test.sh`.
