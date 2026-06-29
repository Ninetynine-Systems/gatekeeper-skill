# Vendored `gk` binaries (air-gapped fallback)

`install/install.sh` prefers a binary from this directory before reaching out to
the network, so an air-gapped or offline machine can install `gk` with no
download. The installer looks for:

```
bin/<os>-<arch>/gk        # e.g. bin/darwin-arm64/gk, bin/linux-x64/gk
bin/windows-x64/gk.exe
```

where `<os>` is `darwin` or `linux` and `<arch>` is `arm64` or `x64`.

## Which triples ship in this repo

Only platforms that have been built and verified are committed here. Today:

| Triple | Present | Notes |
|--------|:-------:|-------|
| `darwin-arm64` | ✅ | `gk 0.1.0`, optimized + stripped |
| `darwin-x64`   | ⬜ | fetched from Releases |
| `linux-x64`    | ⬜ | fetched from Releases |
| `linux-arm64`  | ⬜ | fetched from Releases |
| `windows-x64`  | ⬜ | fetched from Releases |

For any triple not committed here, the installer falls back to downloading the
matching `gk-<os>-<arch>` from GitHub Releases (`GK_RELEASE_BASE`) and verifying
its SHA256 against [`../install/checksums.txt`](../install/checksums.txt).

## Populating more triples for an air-gapped mirror

Build or download the binaries (the release workflow in
[`../.github/workflows/release.yml`](../.github/workflows/release.yml) produces
them for every platform), drop each at `bin/<triple>/gk`, and append its hash:

```sh
( cd bin && shasum -a 256 <triple>/gk ) >> ../install/checksums.txt
```
