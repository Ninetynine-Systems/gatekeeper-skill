#!/bin/sh
# install.sh — obtain the Gatekeeper `gk` CLI.
#
# Layered delivery:
#   1. air-gapped: copy a vendored binary from bin/<triple>/gk next to this script
#   2. otherwise:  download gk-<triple> from $GK_RELEASE_BASE
#
# Environment:
#   GK_RELEASE_BASE  download base URL
#                    (default https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download)
#   PREFIX           install dir (default $HOME/.local/bin); binary lands at $PREFIX/gk
#
# Usage:
#   sh install.sh
#   curl -fsSL https://.../install/install.sh | sh
set -eu

GK_RELEASE_BASE="${GK_RELEASE_BASE:-https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download}"
PREFIX="${PREFIX:-$HOME/.local/bin}"

err() {
  printf 'install.sh: %s\n' "$1" >&2
}

die() {
  err "$1"
  exit 1
}

# Resolve the directory this script lives in (so bin/<triple>/gk can be found
# even when invoked from another cwd). When piped from curl, $0 is "sh"/"-" and
# no script dir exists; the air-gapped path is simply skipped in that case.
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

# Detect OS.
os_raw=$(uname -s)
case "$os_raw" in
  Darwin) os="darwin" ;;
  Linux) os="linux" ;;
  *) die "unsupported OS '$os_raw'. Use install.ps1 on Windows, or build gk from source." ;;
esac

# Detect CPU architecture.
arch_raw=$(uname -m)
case "$arch_raw" in
  arm64 | aarch64) arch="arm64" ;;
  x86_64 | amd64) arch="x64" ;;
  *) die "unsupported architecture '$arch_raw'. Build gk from source for this platform." ;;
esac

triple="${os}-${arch}"
asset="gk-${triple}"

# Pick a checksum tool, if any.
sha_cmd=""
if command -v sha256sum >/dev/null 2>&1; then
  sha_cmd="sha256sum"
elif command -v shasum >/dev/null 2>&1; then
  sha_cmd="shasum -a 256"
fi

# Compute the SHA-256 of a file, printing just the hex digest.
sha256_of() {
  if [ -z "$sha_cmd" ]; then
    return 1
  fi
  # shellcheck disable=SC2086
  $sha_cmd "$1" | awk '{ print $1 }'
}

# Verify $1 against checksums.txt, but ONLY if an entry for "$triple/gk" or the
# asset name is present. Missing entry = nothing to verify against (not an error).
verify_checksum() {
  file="$1"
  checks="$2"
  [ -f "$checks" ] || return 0

  expected=$(
    awk -v a="$asset" -v t="${triple}/gk" '
      /^[[:space:]]*#/ { next }
      NF < 2 { next }
      {
        path = $2
        sub(/^[*]/, "", path)
        if (path == a || path == t) { print $1; exit }
      }
    ' "$checks"
  )

  [ -n "$expected" ] || return 0

  if [ -z "$sha_cmd" ]; then
    err "checksum listed for $triple but no sha256 tool (sha256sum/shasum) found; skipping verification."
    return 0
  fi

  actual=$(sha256_of "$file") || {
    err "could not compute checksum; skipping verification."
    return 0
  }

  if [ "$actual" != "$expected" ]; then
    die "checksum mismatch for $asset (expected $expected, got $actual)."
  fi
  printf 'install.sh: checksum verified for %s\n' "$asset" >&2
}

tmp=""
cleanup() {
  [ -n "$tmp" ] && rm -f "$tmp" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

checksums_file=""
if [ -n "$script_dir" ] && [ -f "${script_dir}/checksums.txt" ]; then
  checksums_file="${script_dir}/checksums.txt"
fi

vendored=""
if [ -n "$script_dir" ]; then
  # bin/ sits beside install/ at the repo root, i.e. one level up from this script.
  candidate="${script_dir}/../bin/${triple}/gk"
  if [ -f "$candidate" ]; then
    vendored="$candidate"
  fi
fi

tmp=$(mktemp 2>/dev/null || mktemp -t gk)
[ -n "$tmp" ] || die "could not create a temp file."

if [ -n "$vendored" ]; then
  printf 'install.sh: using vendored binary %s\n' "$vendored" >&2
  cp "$vendored" "$tmp"
  [ -n "$checksums_file" ] && verify_checksum "$tmp" "$checksums_file"
else
  if ! command -v curl >/dev/null 2>&1; then
    die "no vendored binary for '$triple' and curl is not installed. Install curl or vendor bin/${triple}/gk."
  fi
  url="${GK_RELEASE_BASE}/${asset}"
  printf 'install.sh: downloading %s\n' "$url" >&2
  if ! curl -fsSL "$url" -o "$tmp"; then
    die "download failed: $url (set GK_RELEASE_BASE, or vendor bin/${triple}/gk for air-gapped install)."
  fi
  [ -s "$tmp" ] || die "downloaded file is empty: $url"
  [ -n "$checksums_file" ] && verify_checksum "$tmp" "$checksums_file"
fi

chmod +x "$tmp"

mkdir -p "$PREFIX" || die "could not create install dir '$PREFIX'."
dest="${PREFIX}/gk"
mv "$tmp" "$dest" || die "could not install to '$dest'."
tmp=""

printf 'install.sh: installed gk to %s\n' "$dest" >&2

# PATH guidance.
case ":${PATH:-}:" in
  *":${PREFIX}:"*)
    printf 'install.sh: %s is already on your PATH. Run: gk version\n' "$PREFIX" >&2
    ;;
  *)
    printf 'install.sh: add %s to your PATH, e.g.:\n' "$PREFIX" >&2
    # The literal $PATH below is intended for the user's shell, not this script.
    # shellcheck disable=SC2016
    printf '    export PATH="%s:$PATH"\n' "$PREFIX" >&2
    printf 'install.sh: then run: gk version\n' >&2
    ;;
esac
