# AGENTS.md — Gatekeeper

Run free on reversible work; gate the consequential parts.

- Before any irreversible, expensive-to-undo, or ambiguous action — force-push, prod deploy, deleting data/backups, moving money, external comms, granting access — stop and ask a human.
- Route the ask through the Gatekeeper `gk` CLI: `gk propose "<title>" "<summary>" --consequence "<what happens on approval>" --channel <slug> --wait --json`.
- The process exit code is the verdict: `0` = approved, proceed; `10` = rejected; `11` = timed out; `13` = needs info. Proceed **only** on exit `0` — every other code means stop, retry, or answer.
- Never fabricate or assume a human said yes, and never bypass the gate once it's chosen.

Full skill: [skills/gatekeeper/SKILL.md](skills/gatekeeper/SKILL.md)
