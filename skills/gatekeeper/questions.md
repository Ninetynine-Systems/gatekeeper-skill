# Questions: more than yes or no

An ask has 1 to 4 questions. By default `gk ask` sends one yes-or-no question.

## One question, with flags

```bash
# Choose one
gk ask --title "Which rollout for v2.4?" --kind choose_one \
  --options "canary:Canary 5% first:grant,all:All at once:grant,stop:Do not roll out:deny" \
  --wait --json

# Written answer
gk ask --title "Which releases are safe to delete?" --kind free_text --wait --json
```

`--options` is a comma-separated list of `id:Label` or `id:Label:effect`, with 2 to
6 options. A label given this way cannot contain a comma or a colon; use a
questions file for that. `--question` sets the question text when it should differ
from the title.

## Effects decide the status

| Options | Result | Exit |
|---------|--------|----:|
| Human picks an option marked `grant` | `approved` | 0 |
| Human picks an option marked `deny` | `rejected` | 10 |
| No option in the ask has an effect | `answered` | 0 |

**Mark every option of a question, or none.** If only some have an effect, the
human cannot pick the others: Gatekeeper refuses the answer.

`answered` is a human's choice, not a permission. Read which option they picked.
Mark the "do nothing" option `deny` and the others `grant` when picking one should
allow the action.

## Several questions, with a file

```json
[
  {
    "id": "cutoff",
    "header": "Cutoff",
    "text": "Which releases should I delete?",
    "kind": "choose_one",
    "allow_other": true,
    "options": [
      { "id": "keep5", "label": "All except the latest 5" },
      { "id": "older90", "label": "Older than 90 days" }
    ]
  },
  {
    "id": "go",
    "header": "Go",
    "text": "Delete them now? This cannot be undone.",
    "kind": "confirm",
    "options": [
      { "id": "yes", "label": "Delete", "effect": "grant" },
      { "id": "no", "label": "Stop", "effect": "deny" }
    ]
  }
]
```

```bash
gk ask --title "Clean up old releases" --questions-file questions.json --wait --json
```

- `kind` is `confirm`, `choose_one`, `choose_many` or `text`. (`text` is what
  `--kind free_text` sends.)
- `confirm` needs at least one `grant` and one `deny` option. `text` has no options.
- `allow_other` lets the human write their own answer.
- People answer an ask with several questions in the web app.

## Read the answer

`answers` has one entry per person who answered. In each entry, `answers` is keyed
by question ID. With flags, the question ID is `q1`.

```bash
jq -r '.answers[-1].answers.q1.selected[0]' result.json   # chosen option
jq -r '.answers[-1].answers.q1.text' result.json          # written answer
jq -r '.answers[-1].answers.cutoff.other // empty' result.json   # their own option
```

A person can add a `note` next to any answer. Read it: it may limit what they
approved.
