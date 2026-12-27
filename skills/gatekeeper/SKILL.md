---
name: gatekeeper
description: Use when an AI agent needs a human to approve, decide, grant permission, or answer a question before an irreversible, risky, or ambiguous action — force-push, production deploy, deleting data or backups, moving money, sending external comms, granting access. Routes the ask to a human through the Gatekeeper `gk` CLI and blocks on their answer (process exit code = proceed / stop).
---

# Gatekeeper: put a human in the loop

Run free on reversible work. **Gate the consequential parts.** When an action is
irreversible, expensive to undo, or you are unsure, you open an
**ask** for a human through the `gk` CLI and **block on their answer**. The exit
code of `gk ask --wait` is the contract: `0` means a human approved and you
proceed; anything else means stop or answer a question.

## 1. When to use — the gate pattern

Do the reversible work yourself. Stop at the edge of anything you cannot cleanly
take back, then gate it. If it is irreversible, expensive to undo, or you are
unsure → gate it.

| Red flag | Why it gates |
|----------|--------------|
| `git push --force` to a shared branch | Rewrites history others depend on |
| `DROP TABLE`, `DELETE` without a WHERE, destructive migrations | Data loss |
| Production deploy / release | User-facing blast radius |
| Refund, payment, transfer — moving money | Cannot un-send funds |
| Mass or external email / customer comms | Cannot un-send a message |
| `rm -rf` on real data or volumes | Irreversible deletion |
| Rotating production credentials / secrets | Can lock out live systems |
| Deleting backups or snapshots | Removes the recovery path |
| Granting production or admin access | Expands the trust boundary |

When in doubt, gate. A blocked agent is recoverable; an executed irreversible
action is not.

## 2. The one command that matters

Open an ask, wait for the human, and branch on the exit code:

```bash
gk ask \
  --title "<what you want to do>" \
  --context "<why, and what you checked>" \
  --consequence "<what happens if a human approves>" \
  --channel <slug> \
  --wait --timeout 15m --json
case $? in
  0)  echo "approved: proceed" ;;
  10) echo "rejected: do NOT proceed" ;;
  11) echo "expired: no human answered in time" ;;
  12) echo "cancelled: do NOT proceed" ;;
  13) echo "needs info: gk reply, then gk wait" ;;
  14) echo "still open when --timeout ended: gk wait again, or stop" ;;
  *)  echo "error: read stderr, do NOT proceed" ;;
esac
```

**Always pass `--wait`.** Without it, `gk ask` exits `0` as soon as the ask is
*created*. That is not an approval. To wait for an ask that already exists, use
`gk wait <ask_id> --timeout 15m`; it has the same exit codes.

`--timeout` is how long *you* wait (default `5m`). The ask stays open after that,
so exit `14` is not a "no". `--json` prints the ask, including `id`, `status`,
`answers` and `comments`, on stdout.

## 3. Pick the kind of ask

| You need | Use | Read |
|----------|-----|------|
| Yes or no | the default (`--kind confirm`) | the exit code |
| One choice from a list | `--kind choose_one --options "id:Label,id:Label"` | the chosen id |
| Several choices | `--kind choose_many --options ...` | the chosen ids |
| A written answer | `--kind free_text` | the text |
| Up to 4 questions together | `--questions-file questions.json` | each answer |

For anything except yes or no, exit `0` can mean **answered**, not **approved**.
Read the answer and act on it. Even an option like "do nothing" exits `0`, unless
you mark the options with `:grant` and `:deny`. See [questions.md](questions.md).

## 4. When the human asks you something (exit `13`)

```bash
gk show <ask_id> --json                        # the question is in "comments"
gk reply <ask_id> --body "<your answer>"       # puts the ask back to open
gk wait <ask_id> --timeout 15m --json          # wait again
```

Use `gk reply`, not `gk comment`: a comment leaves the ask in `needs_info`. Limit
the number of rounds, and stop if it never settles.

## 5. Exit codes

**Fail closed.** If you cannot get a human's yes, do **not** do the dangerous thing.

| Code | Meaning | Do |
|----:|---------|----|
| 0 | with `--wait` or `gk wait`: approved or answered | proceed, or act on the answer |
| 1 | error: network, sign-in, permission, or server | stop; read stderr |
| 2 | wrong flags or arguments | fix the command |
| 10 | rejected | stop |
| 11 | expired; never auto-approved | stop |
| 12 | cancelled | stop |
| 13 | the human needs more information | `gk reply`, then `gk wait` |
| 14 | still open when `--timeout` ended | `gk wait` again, or stop |

After exit `1` you may retry the same command only if you passed the same
`--idempotency-key`. Otherwise a retry can open a second ask.

## 6. Preflight and identity

```bash
gk version          # gk is installed
gk counts --json    # exit 0: the server is reachable and your key works
```

If either fails, see [setup.md](setup.md).

**You must not be able to approve your own ask.** Gatekeeper refuses it: nobody
can answer an ask made with their own account or key. So the agent needs its own
**bot** and a key made for that bot (`gk keys create --bot`). A bot can never
answer an ask. In the General channel of a new workspace, the person who runs the
agent can approve its asks; in other channels another person may have to. Do not run an agent on an owner, admin or
approver key: it could answer other people's asks.

## 7. Hard rules / anti-patterns

- **Proceed only on exit `0` from `gk ask --wait` or `gk wait`.** Every other code
  means do not proceed.
- **Never read a plain `gk ask` as approval.** Without `--wait`, exit `0` only
  means the ask was created.
- **Never fabricate or assume a human said yes.** The answer is the exit code and
  the JSON, not your guess.
- **Never bypass the gate once you have chosen to gate.** No back-door execution
  after a reject, expiry, or cancel.
- **Do exactly what was approved.** If the plan changes, open a new ask. Use
  `--follows <ask_id>` to link it to the first one.
- **Always write a real `--consequence`** that says what happens on approval.
- **Do not poll in a loop.** `--wait` and `gk wait` already block on the server.
- **Pick the right `--channel`** so the right people see the ask.

## 8. Match the gate to the risk

A gate is only as good as the human decision behind it. Three rules keep gates
meaningful instead of theater:

- **Calibrate — don't over-gate.** Gate the genuinely irreversible or
  high-blast-radius. If you gate trivially reversible work "to cover yourself,"
  humans start reflexively clicking approve and the gate becomes a rubber stamp.
  "When in doubt, gate" resolves *real* doubt — it is not a license to gate
  everything.
- **Give the human what they need to decide.** A gate's quality is the quality of
  what the approver sees. Attach the evidence with `--attach <file>` — the diff for a
  force-push, the order history for a refund, the plan for a deploy — and state the
  real blast radius in `--consequence`. A blind approval is worse than no gate.
- **Use a stricter channel for bigger actions.** A channel can need more than one
  approval, or an identity check. People set this in the web app; you only choose
  the channel with `--channel`.

## 9. Reference

- [setup.md](setup.md) — install `gk`, give the agent an account, check that it works.
- [command-reference.md](command-reference.md) — the `gk` commands an agent needs.
- [questions.md](questions.md) — choices, written answers, and several questions.
- [patterns.md](patterns.md) — recipes: gate an action, choose, answer back, CI, retries.
