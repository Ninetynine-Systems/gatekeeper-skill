# Gatekeeper approval gate (GitHub Action)

Block a CI job until a [Gatekeeper](https://gatekeeper.now) ask is approved. The
action opens an ask carrying your CI context and runs `gk ask --wait`;
an approval lets the job continue, anything else fails it.

## Usage

```yaml
- uses: Ninetynine-Systems/gatekeeper-skill/integrations/github-action@a7f5ce0325172ab141e2cbdec42a236542f67ee4 # gk 1.0.0
  with:
    server-url: https://gatekeeper.example.com
    workspace: acme
    api-key: ${{ secrets.GATEKEEPER_API_KEY }}
    title: "Deploy ${{ github.ref_name }} to production"
    summary: "Release ${{ github.sha }} to prod."
    consequence: "Live traffic moves to the new build."
    channel: deploys
    timeout: 2h
```

The long code after `@` fixes the exact version, so later changes here cannot
change your gate. A full workflow is in
[examples/deploy-gate.yml](examples/deploy-gate.yml).

The action runs on Linux and macOS runners. In another CI system, install `gk`
and call `gk ask --wait` yourself; see
[ci-deploy-gate.sh](../../skills/gatekeeper/examples/ci-deploy-gate.sh).

## Inputs

| Input | Required | Default | Description |
|---|---|---|---|
| `server-url` | yes | — | Gatekeeper base URL |
| `workspace` | yes | — | Workspace slug |
| `api-key` | yes | — | API key with the `ask.create` and `ask.read` scopes (store as a secret) |
| `title` | yes | — | Ask title |
| `summary` | yes | — | What/why |
| `consequence` | no | — | What happens on approval |
| `channel` | no | `general` | Channel slug |
| `timeout` | no | `1h` | How long to wait |
| `gk-version` | no | `gk-v1.0.0` | `gk` release to download |
| `idempotency-key` | no | run id | Running the same workflow run again reuses its ask and its answer. Set your own key when one run has more than one gate, or when every attempt needs a new approval (add `${{ github.run_attempt }}`) |

## Outputs

`ask-id`, `ask-url`, `status`.

## Prerequisites

1. **A bot with its own API key**, stored as a repository or environment secret.
   A person makes them once:

   ```bash
   gk login --url https://gatekeeper.example.com --workspace acme --join-code
   gk bots create --name "GitHub Actions"      # prints the bot ID first
   gk keys create --bot <bot_id> --name github-actions \
     --scope ask.create --scope ask.read       # prints the key once
   ```

   Add the bot to the channel it asks in. More about who can approve its asks is
   in [setup](../../skills/gatekeeper/setup.md#2-give-the-agent-its-own-bot-and-key-a-person-does-this).
2. **The runner must reach `server-url`.** GitHub-hosted runners need a publicly
   reachable or tunneled server; otherwise use a self-hosted runner on the
   Gatekeeper network.

## Exit behavior

Approved → the step succeeds and the job continues. Rejected, expired,
cancelled, needs-info, or still open → the step fails (blocking later steps).

## CI context attached to every ask

The action adds the repository, ref, commit, actor, workflow, and run link to the
ask's context, so approvers can see exactly what they're approving.
