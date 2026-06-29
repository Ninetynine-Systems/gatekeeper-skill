---
name: gatekeeper
description: Use when an AI agent needs a human to approve, decide, grant permission, or answer a question before an irreversible, risky, or ambiguous action — force-push, production deploy, deleting data or backups, moving money, sending external comms, granting access. Routes the ask to a human through the Gatekeeper `gk` CLI and blocks on their verdict (process exit code = proceed / stop).
---

# Gatekeeper: put a human in the loop

Run free on reversible work. **Gate the consequential parts.** When an action is
irreversible, expensive to undo, or you are unsure, you (the **Requester**) raise a
**Proposal** to a human through the `gk` CLI and **block on their verdict**. The
process exit code is the whole contract: `0` means a human approved and you proceed;
anything else means stop, retry, or answer.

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

Raise a Proposal, wait for the human, and branch on the exit code:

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

`--wait` blocks until a human decides (default `15m`), then maps the **Decision**
to the exit code. `--json` puts the structured result on stdout so you can read
fields like `selected_option_ids`. Never assume the verdict — read `$?`.

## 3. Decision tree

```dot
digraph gate {
  rankdir=LR;
  node [shape=box, style=rounded];

  start  [label="About to act"];
  rev    [label="Reversible &\ncheap to undo?", shape=diamond];
  doit   [label="Just do it\n(no gate)"];
  gate   [label="Gate it:\ngk propose --wait --json"];
  pick   [label="Pick the ask", shape=diamond];

  approve [label="Binary approval\n(approve / reject)"];
  choose  [label="Choose an option\n(single-select schema)"];
  ask     [label="Ask question(s)\n(multi-option or needs_info)"];
  grant   [label="Time-boxed grant\n(--grant DUR)"];

  start -> rev;
  rev -> doit  [label="yes"];
  rev -> gate  [label="no"];
  gate -> pick;
  pick -> approve;
  pick -> choose;
  pick -> ask;
  pick -> grant;
}
```

## 4. Recipes

Each maps to a fuller, runnable recipe in [patterns.md](patterns.md).

- **(a) Permission gate (binary).** Plain approve/reject. `gk propose … --wait --json`,
  block, branch on `$?`. Proceed only on `0`. See
  [patterns.md](patterns.md) and [examples/gate-irreversible-action.sh](examples/gate-irreversible-action.sh).
- **(b) Decision among options (single-select).** Attach a single-select **Decision
  schema** with `--decision-schema <FILE|->`; on exit `0` read `selected_option_ids`
  from the `--json` output to learn which option the human chose. See
  [decision-schemas.md](decision-schemas.md).
- **(c) Ask one or many questions.** Either a multi-option ask, or the `needs_info`
  loop: the human asks for more (exit `13`), you answer with `gk comment <id> "<body>"`,
  then re-block with `gk wait <id> --for <dur>`. See
  [examples/ask-a-question.sh](examples/ask-a-question.sh).
- **(d) Time-boxed grant.** A human grants access for a bounded window: the approver
  decides with `--grant <DUR>` (e.g. `1h`), and the Grant duration comes back in the
  `--json` result. Attach evidence to any Proposal with `--attach <FILE>`
  (e.g. `--attach diff.patch`).

## 5. Exit codes

Proceed **only on exit `0`**. Every other code is a real outcome — handle it
(stop / retry / answer); never ignore it.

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

`--wait`/`wait` map status → code: approved→0, rejected→10, timed_out→11,
cancelled→12, needs_info→13, resolved→15, pending/unknown→14.

## 6. Preflight & identity

Before proposing, confirm you can reach Gatekeeper and know who you are:

```bash
gk health   # exit 0 → server reachable
gk whoami   # exit 0 → token resolves to your bot identity
```

If either fails (exit `3` auth, exit `4` network) or the token is unset, see
[setup.md](setup.md). The agent runs as a **bot** key scoped to
`proposal.create proposal.read` — enough to raise and read Proposals, nothing more.

## 7. Hard rules / anti-patterns

- **Proceed only on `0`.** Treat every other exit code as "do not proceed."
- **Never fabricate or assume a human said yes.** The verdict is `$?`, not your guess.
- **Never bypass the gate once you have chosen to gate.** No back-door execution
  after a reject, timeout, or cancel.
- **Always `--json`** so the result is machine-readable.
- **Always a real `--consequence`** — state plainly what happens on approval.
- **Don't busy-poll.** Use `--wait` (or `gk wait`); never loop `gk show` in a spin.
- **Set sane `--valid-for` / `--wait`** windows so a Proposal neither blocks forever
  nor expires before a human can answer.
- **Pick the right `--channel`** so the right people see and decide the Proposal.

## 8. Reference

- [command-reference.md](command-reference.md) — every `gk` command, flag, env var, and the exit-code table.
- [decision-schemas.md](decision-schemas.md) — binary / single / multi modes and the four effect kinds.
- [patterns.md](patterns.md) — fuller, runnable recipes for each gate shape.
- [setup.md](setup.md) — install `gk`, authenticate, create the bot identity, preflight.

The same `gk` CLI can also *decide* (`approve` / `reject` / `info`) — see
[command-reference.md](command-reference.md).
