# Patterns

Each recipe proceeds only on exit `0`. Setup is in [setup.md](setup.md), exit
codes in [command-reference.md](command-reference.md).

## 1. Gate one irreversible action

```bash
gk ask --title "Force-push main to drop the leaked commit" \
  --context "A secret was committed in 3f2a91c. The key is already rotated." \
  --consequence "main is rewritten; everyone must reset their local copy." \
  --channel infra \
  --attach diff.patch \
  --wait --timeout 30m --json \
  && git push --force-with-lease origin main
```

`&&` is enough when every other result means stop. Full script:
[examples/gate-irreversible-action.sh](examples/gate-irreversible-action.sh).

## 2. Let the human choose

Exit `0` says a human answered; the JSON says what. Full script:
[examples/ask-a-question.sh](examples/ask-a-question.sh). Details:
[questions.md](questions.md).

## 3. Answer the human's question, then wait again

```bash
id=$(gk ask --title "Export customer 8812's data" \
  --consequence "A CSV with their account data is created." \
  --json | jq -r .id)

for round in 1 2 3; do
  gk wait "$id" --timeout 30m --json >result.json && status=0 || status=$?
  [ "$status" -eq 13 ] || break
  jq -r '.comments[-1].body' result.json          # what the human asked
  gk reply "$id" --body "Profile and order history. No payment data."
done
[ "$status" -eq 0 ] || { echo "no approval (exit $status): not exporting" >&2; exit 1; }
```

Write the reply from the question you read. Never invent the answer. If you do not
know it, ask the person you work for.

## 4. Gate a deploy in CI

Give the job a long enough `--timeout` and an `--idempotency-key` that belongs to
this deploy. Then a re-run finds the same ask instead of opening another one.
Full script: [examples/ci-deploy-gate.sh](examples/ci-deploy-gate.sh).

## 5. Retry safely

```bash
gk ask --title "Deploy $VER" --consequence "$VER goes live." \
  --idempotency-key "deploy-$VER" --wait --json
```

- The same key with the same content returns the same ask, also after it was
  answered. The same key with different content is an error.
- Retry exit `1` a few times with a pause, using the same key. `gk` already
  retries short network failures while it waits.
- Never retry exit `10`. A no is a no.

## 6. Work on something else while you wait

Open the ask without `--wait`, keep its ID, do reversible work, then check:

```bash
id=$(gk ask --title "Deploy $VER" --consequence "$VER goes live." --json | jq -r .id)
# ... other work ...
gk wait "$id" --timeout 15m --json    # only this exit code is the answer
```

In Claude Code, `gk hook wake "$id" --timeout 15m` prints one JSON event when the
human answers.

## 7. A chain of steps

When an approved step leads to another one that needs approval, link them:
`gk ask --title "Step 2: switch traffic" --follows "$first_id" --wait`. The
approver sees both. Each step needs its own yes.
