# Changelog

All notable changes to this project are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [0.2.0] - Unreleased

### Changed

- The skill teaches the current `gk` 1.0 commands: `gk ask` replaces `gk propose`,
  and `gk reply` answers a human's question. Exit codes 3 to 9 and 15 are gone.
- Setup uses a Requester member account for the agent, and needs `GATEKEEPER_WORKSPACE`.
- The installers download `gk-<os>-<arch>` with Go names (`amd64`, `arm64`), always
  verify `SHA256SUMS`, and support `GK_VERSION`. Run them again to update.

### Removed

- The vendored macOS binary (the old `gk` 0.1.0), `install/checksums.txt`,
  `install/gk-update.sh`, and the unfinished release workflow. `gk` releases are
  built in the gatekeeper repository and published here.

## [0.1.0] - 2026-06-29

### Added

- Initial gatekeeper skill, installer, and per-runtime manifests.
