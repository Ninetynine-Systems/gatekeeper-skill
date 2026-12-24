# AGENTS.md — Gatekeeper

Run free on reversible work; gate the consequential parts.

- Before any irreversible, expensive-to-undo, or ambiguous action — force-push, prod deploy, deleting data/backups, moving money, external comms, granting access — stop and ask a human.
- Route the ask through the Gatekeeper `gk` CLI: `gk ask --title "<title>" --context "<why>" --consequence "<what happens on approval>" --wait --timeout 15m --json`.
- With `--wait`, the exit code is the verdict: `0` = approved, proceed; `10` = rejected; `11` = expired; `13` = needs info (`gk reply`, then `gk wait`); `14` = still open. Proceed **only** on exit `0`. Without `--wait`, exit `0` only means the ask was created.
- Never fabricate or assume a human said yes, and never bypass the gate once it's chosen.

Full skill: [skills/gatekeeper/SKILL.md](skills/gatekeeper/SKILL.md)
