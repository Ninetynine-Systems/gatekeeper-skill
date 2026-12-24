#!/bin/sh
# install.sh — install the Gatekeeper `gk` CLI on Linux or macOS.
#
#   curl -fsSL https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.sh | sh
#
# Run it again to update. Environment:
#   GK_VERSION       release tag to install, e.g. gk-v1.0.0 (default: latest)
#   GK_RELEASE_BASE  URL of a folder holding gk-<os>-<arch> and SHA256SUMS, for a
#                    mirror or an offline copy (file:///path); overrides GK_VERSION
#   PREFIX           install directory (default: $HOME/.local/bin)
#
# Asset names are a contract with release-gk.yml in the gatekeeper repository.
set -eu

releases="https://github.com/Ninetynine-Systems/gatekeeper-skill/releases"
if [ -n "${GK_VERSION:-}" ]; then
  base="${releases}/download/${GK_VERSION}"
else
  base="${releases}/latest/download"
fi
base="${GK_RELEASE_BASE:-$base}"
prefix="${PREFIX:-$HOME/.local/bin}"

say() { printf 'install.sh: %s\n' "$1" >&2; }
die() { say "$1"; exit 1; }

case "$(uname -s)" in
  Linux) os="linux" ;;
  Darwin) os="darwin" ;;
  *) die "unsupported OS '$(uname -s)'. On Windows, use install.ps1." ;;
esac
case "$(uname -m)" in
  x86_64 | amd64) arch="amd64" ;;
  arm64 | aarch64) arch="arm64" ;;
  *) die "unsupported CPU '$(uname -m)'. gk is built for amd64 and arm64." ;;
esac
asset="gk-${os}-${arch}"

command -v curl >/dev/null 2>&1 || die "curl is required."
if command -v sha256sum >/dev/null 2>&1; then
  sha256() { sha256sum "$1" | awk '{ print $1 }'; }
elif command -v shasum >/dev/null 2>&1; then
  sha256() { shasum -a 256 "$1" | awk '{ print $1 }'; }
else
  die "sha256sum or shasum is required to verify the download."
fi

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
trap 'exit 1' HUP INT TERM

say "downloading ${base}/${asset}"
curl -fsSL "${base}/${asset}" -o "${tmp}/gk" || die "download failed: ${base}/${asset}"
curl -fsSL "${base}/SHA256SUMS" -o "${tmp}/SHA256SUMS" || die "download failed: ${base}/SHA256SUMS"

want=$(awk -v a="$asset" '{ sub(/^[*]/, "", $2) } $2 == a { print $1; exit }' "${tmp}/SHA256SUMS")
[ -n "$want" ] || die "SHA256SUMS has no entry for ${asset}; nothing was installed."
got=$(sha256 "${tmp}/gk")
[ "$got" = "$want" ] || die "checksum mismatch for ${asset} (want ${want}, got ${got}); nothing was installed."

chmod 755 "${tmp}/gk"
version=$("${tmp}/gk" version) || die "the downloaded gk does not run on this machine; nothing was installed."
mkdir -p "$prefix" || die "cannot create ${prefix}"
mv -f "${tmp}/gk" "${prefix}/gk" || die "cannot write to ${prefix}"
say "installed ${version} to ${prefix}/gk"

case ":${PATH:-}:" in
  *":${prefix}:"*) ;;
  *)
    say "add it to your PATH:"
    # $PATH is for the user's shell, not this script.
    # shellcheck disable=SC2016
    printf '    export PATH="%s:$PATH"\n' "$prefix" >&2
    ;;
esac
