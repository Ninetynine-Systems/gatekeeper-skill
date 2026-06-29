#!/bin/sh
# gk-update.sh — update an installed Gatekeeper `gk` CLI to the latest version.
#
# Strategy:
#   1. If `gk` is on PATH and exposes a `self-update` (or `update`) subcommand,
#      hand off to it.
#   2. Otherwise, re-run install.sh against the latest release.
#
# Environment:
#   GK_RELEASE_BASE  passed through to install.sh
#                    (default https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download)
#   PREFIX           passed through to install.sh (default $HOME/.local/bin)
set -eu

err() {
  printf 'gk-update.sh: %s\n' "$1" >&2
}

die() {
  err "$1"
  exit 1
}

# Resolve the directory this script lives in, so we can find a sibling install.sh.
script_dir=""
case "${0:-}" in
  sh | -sh | bash | -bash | dash | -dash | "" | -)
    script_dir=""
    ;;
  *)
    if [ -f "$0" ]; then
      script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
    fi
    ;;
esac

# Prefer the binary's own self-update if it advertises one.
if command -v gk >/dev/null 2>&1; then
  help_text=$(gk help 2>/dev/null || gk --help 2>/dev/null || true)
  if printf '%s\n' "$help_text" | grep -Eq '(^|[[:space:]])self-update([[:space:]]|$)'; then
    err "delegating to 'gk self-update'."
    exec gk self-update
  fi
  if printf '%s\n' "$help_text" | grep -Eq '(^|[[:space:]])update([[:space:]]|$)'; then
    err "delegating to 'gk update'."
    exec gk update
  fi
fi

# Fall back to re-running the installer for the latest release.
err "no native self-update found; re-running install.sh for the latest release."

installer=""
if [ -n "$script_dir" ] && [ -f "${script_dir}/install.sh" ]; then
  installer="${script_dir}/install.sh"
fi

if [ -n "$installer" ]; then
  exec sh "$installer"
fi

# No local installer next to us (e.g. this script was piped from curl): pull it
# from the release base and run it.
base="${GK_RELEASE_BASE:-https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download}"
if ! command -v curl >/dev/null 2>&1; then
  die "install.sh not found next to this script and curl is unavailable; cannot self-update."
fi
err "fetching installer from ${base}/install.sh"
curl -fsSL "${base}/install.sh" | sh
