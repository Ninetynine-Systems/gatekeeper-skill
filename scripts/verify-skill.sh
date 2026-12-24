#!/usr/bin/env bash
#
# verify-skill.sh — mechanical checks for the gatekeeper agent skill.
#
# Checks:
#   (a) skills/gatekeeper/SKILL.md has --- frontmatter with name: and description:
#   (b) every markdown relative link under skills/gatekeeper/ resolves to a file
#   (c) every examples/*.sh passes shellcheck (if installed; else warn)
#   (d) every *.json in the repo parses via python3
#   (e) every runtime/plugin manifest plugin.json parses via python3
#   (f) every `gk` command and flag in the docs and examples exists in the
#       installed gk (set GK_BIN to choose one; warns if there is none)
#
# Prints "OK" on success; exits non-zero on any failure.

set -eu

# Resolve repo root from this script's location (scripts/ is one level down).
script_dir=$(unset CDPATH; cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(unset CDPATH; cd -- "$script_dir/.." && pwd)
cd "$repo_root"

skill_dir="skills/gatekeeper"
skill_md="$skill_dir/SKILL.md"

fail_count=0

fail() {
  printf 'FAIL: %s\n' "$1" >&2
  fail_count=$((fail_count + 1))
}

warn() {
  printf 'WARN: %s\n' "$1" >&2
}

# ---------------------------------------------------------------------------
# (a) SKILL.md frontmatter with name: and description:
# ---------------------------------------------------------------------------
check_frontmatter() {
  if [ ! -f "$skill_md" ]; then
    fail "missing $skill_md"
    return
  fi

  # First non-empty line must be the opening '---' fence.
  first_line=$(sed -n '1p' "$skill_md")
  if [ "$first_line" != "---" ]; then
    fail "$skill_md does not start with '---' frontmatter"
    return
  fi

  # Extract the frontmatter block: lines between the first and second '---'.
  fm=$(awk '
    NR == 1 && $0 == "---" { in_fm = 1; next }
    in_fm && $0 == "---"   { exit }
    in_fm                  { print }
  ' "$skill_md")

  if ! printf '%s\n' "$fm" | grep -Eq '^[[:space:]]*name:[[:space:]]*\S'; then
    fail "$skill_md frontmatter missing a non-empty 'name:'"
  fi
  if ! printf '%s\n' "$fm" | grep -Eq '^[[:space:]]*description:[[:space:]]*\S'; then
    fail "$skill_md frontmatter missing a non-empty 'description:'"
  fi
}

# ---------------------------------------------------------------------------
# (b) Markdown relative links resolve to existing files.
# ---------------------------------------------------------------------------
check_links() {
  if [ ! -d "$skill_dir" ]; then
    fail "missing $skill_dir"
    return
  fi

  # Iterate over every markdown file under the skill dir.
  find "$skill_dir" -type f -name '*.md' | while IFS= read -r md; do
    md_parent=$(dirname "$md")

    # Pull every ](target) link target, one per line.
    grep -oE '\]\([^)]+\)' "$md" 2>/dev/null \
      | sed -e 's/^](//' -e 's/)$//' \
      | while IFS= read -r target; do
          [ -n "$target" ] || continue

          # Skip absolute URLs, mailto, and in-page anchors.
          case "$target" in
            http://* | https://* | mailto:* | '#'*)
              continue
              ;;
          esac

          # Strip any #fragment and ?query suffix from the path.
          path=${target%%#*}
          path=${path%%\?*}
          [ -n "$path" ] || continue

          # Resolve relative to the markdown file's directory.
          case "$path" in
            /*) resolved="$path" ;;
            *)  resolved="$md_parent/$path" ;;
          esac

          if [ ! -e "$resolved" ]; then
            printf 'FAIL: broken link in %s -> %s\n' "$md" "$target" >&2
            # Record the failure for the parent shell via a marker file.
            printf 'x' >>"$link_fail_marker"
          fi
        done
  done
}

# ---------------------------------------------------------------------------
# (c) examples/*.sh pass shellcheck (if installed).
# ---------------------------------------------------------------------------
check_examples() {
  examples_dir="$skill_dir/examples"
  if [ ! -d "$examples_dir" ]; then
    return
  fi

  # Collect example scripts (may legitimately be none).
  set --
  for f in "$examples_dir"/*.sh; do
    [ -e "$f" ] || continue
    set -- "$@" "$f"
  done
  [ "$#" -gt 0 ] || return

  if command -v shellcheck >/dev/null 2>&1; then
    if ! shellcheck "$@"; then
      fail "shellcheck reported issues in examples/*.sh"
    fi
  else
    warn "shellcheck not installed — skipped examples/*.sh lint"
  fi
}

# ---------------------------------------------------------------------------
# (d) Every *.json in the repo parses via python3.
# ---------------------------------------------------------------------------
check_json() {
  if ! command -v python3 >/dev/null 2>&1; then
    fail "python3 not installed — cannot validate JSON"
    return
  fi

  # Find all JSON files, pruning common vendored/VCS dirs.
  find . \
    \( -name .git -o -name node_modules -o -name target \) -prune -o \
    -type f -name '*.json' -print \
    | while IFS= read -r json; do
        if ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$json" 2>/dev/null; then
          printf 'FAIL: invalid JSON: %s\n' "$json" >&2
          printf 'x' >>"$json_fail_marker"
        fi
      done
}

# ---------------------------------------------------------------------------
# (e) Every runtime/plugin manifest plugin.json parses via python3.
# ---------------------------------------------------------------------------
check_manifests() {
  if ! command -v python3 >/dev/null 2>&1; then
    fail "python3 not installed — cannot validate plugin manifests"
    return
  fi

  found_any=0
  for manifest in \
    .claude-plugin/plugin.json \
    .codex-plugin/plugin.json \
    .cursor-plugin/plugin.json \
    .kimi-plugin/plugin.json \
    .pi/plugin.json \
    .opencode/plugin.json
  do
    [ -f "$manifest" ] || continue
    found_any=1
    if ! python3 -c 'import json,sys; json.load(open(sys.argv[1]))' "$manifest" 2>/dev/null; then
      fail "invalid plugin manifest: $manifest"
    fi
  done

  if [ "$found_any" -eq 0 ]; then
    warn "no plugin manifests found to validate"
  fi
}

# ---------------------------------------------------------------------------
# (f) Documented gk commands and flags exist in the real CLI.
# ---------------------------------------------------------------------------
check_gk_contract() {
  gk_bin="${GK_BIN:-$(command -v gk || true)}"
  if [ -z "$gk_bin" ]; then
    warn "gk not installed — skipped the check of documented commands and flags"
    return
  fi
  if ! python3 -I scripts/check-gk-docs.py "$gk_bin"; then
    fail "docs mention gk commands or flags that '$("$gk_bin" version)' does not have"
  fi
}

# Marker files let subshells (spawned by piped `while` loops) report failures
# back to this top-level shell, which then folds them into fail_count.
tmp_dir=$(mktemp -d)
trap 'rm -rf "$tmp_dir"' EXIT INT TERM
link_fail_marker="$tmp_dir/link_fail"
json_fail_marker="$tmp_dir/json_fail"
: >"$link_fail_marker"
: >"$json_fail_marker"

check_frontmatter
check_links
check_examples
check_json
check_manifests
check_gk_contract

# Fold subshell-detected failures into the count.
if [ -s "$link_fail_marker" ]; then
  fail "one or more broken markdown links (see above)"
fi
if [ -s "$json_fail_marker" ]; then
  fail "one or more invalid JSON files (see above)"
fi

if [ "$fail_count" -ne 0 ]; then
  printf '%d check(s) failed.\n' "$fail_count" >&2
  exit 1
fi

printf 'OK\n'
