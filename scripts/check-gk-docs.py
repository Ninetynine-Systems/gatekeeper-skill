"""Check that every `gk` command and flag in the docs exists in a real gk.

The skill once taught commands that gk no longer had; this catches that drift.
Usage: python3 scripts/check-gk-docs.py <path-to-gk>
"""

import glob
import re
import subprocess
import sys

FILES = ["README.md", "AGENTS.md", "tests/TESTING.md"]
FILES += glob.glob("skills/gatekeeper/**/*.md", recursive=True)
FILES += glob.glob("skills/gatekeeper/examples/*.sh")
FILES += glob.glob("integrations/*/README.md")
GROUPS = {"keys", "bots", "channels", "saved-asks", "ledger", "hook"}
NO_FLAGS = {"help", "version"}

gk = sys.argv[1]
known: dict[str, set[str]] = {}


def flags_of(command: str) -> set[str]:
    """Return the flags `gk <command> --help` lists; empty if there is no such command."""
    if command not in known:
        run = subprocess.run([gk, *command.split(), "--help"], capture_output=True, text=True)
        text = run.stdout + run.stderr
        found = set(re.findall(r"^  -([a-z][a-z-]*)", text, re.M))
        known[command] = set() if "unknown" in text else found
    return known[command]


errors = []
for path in FILES:
    text = open(path, encoding="utf-8").read().replace("\\\n", " ")
    if path.endswith(".sh"):
        text = "\n".join(line for line in text.splitlines() if not line.lstrip().startswith("#"))
        # Scripts may build the flags in an array: check every flag against `ask`.
        for flag in re.findall(r"(?<![\w-])--([a-z][a-z-]+)", re.sub(r"\b(git|jq) .*", "", text)):
            if flag not in flags_of("ask"):
                errors.append(f"{path}: gk ask --{flag}")
    # A command runs from `gk` to the end of its line, code span, or pipeline step.
    for match in re.finditer(r"(?<![\w/.`-])`?gk ([a-z][a-z-]*)([^`\n|;]*)", text):
        line = text[text.rfind("\n", 0, match.start()) + 1 : match.start()]
        in_code = match.group(0).startswith("`") or re.search(r"(^|\$\(|[;&|]|=)\s*$", line)
        if not in_code:
            continue  # prose such as "gk is installed"
        command, rest = match.group(1), re.sub(r'"[^"]*"', '""', match.group(2))
        if command in GROUPS:
            command += " " + rest.split()[0]
        if command in NO_FLAGS:
            continue
        if not flags_of(command):
            errors.append(f"{path}: gk {command}")
            continue
        for flag in re.findall(r"(?<![\w-])--([a-z][a-z-]+)", rest.split(" && ")[0]):
            if flag not in flags_of(command) | {"help"}:
                errors.append(f"{path}: gk {command} --{flag}")

for error in sorted(set(errors)):
    print(f"FAIL: not in this gk: {error}", file=sys.stderr)
print(f"checked {len(known)} gk commands", file=sys.stderr)
sys.exit(1 if errors else 0)
