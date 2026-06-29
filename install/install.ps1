<#
.SYNOPSIS
    install.ps1 — obtain the Gatekeeper `gk` CLI on Windows (windows-x64).

.DESCRIPTION
    Layered delivery:
      1. air-gapped: copy a vendored binary from bin\windows-x64\gk.exe next to this script
      2. otherwise:  download gk-windows-x64.exe from $GK_RELEASE_BASE

    Environment:
      GK_RELEASE_BASE  download base URL
                       (default https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download)
      PREFIX           install dir (default $HOME\.local\bin); binary lands at $PREFIX\gk.exe

.EXAMPLE
    powershell -ExecutionPolicy Bypass -File install.ps1
#>

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Die([string]$msg) {
    Write-Error "install.ps1: $msg"
    exit 1
}

$releaseBase = if ($env:GK_RELEASE_BASE) {
    $env:GK_RELEASE_BASE
} else {
    'https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download'
}

$prefix = if ($env:PREFIX) { $env:PREFIX } else { Join-Path $HOME '.local\bin' }

# Detect architecture. Only windows-x64 is published.
$archRaw = $env:PROCESSOR_ARCHITECTURE
switch ($archRaw) {
    'AMD64' { $arch = 'x64' }
    'x86'   { $arch = 'x64' }   # 32-bit shell on 64-bit Windows still runs x64 binaries
    default { Die "unsupported architecture '$archRaw'. Only windows-x64 is published; build gk from source." }
}

$triple = "windows-$arch"
$asset  = "gk-$triple.exe"

# Resolve this script's directory for the air-gapped path.
$scriptDir = $null
if ($PSCommandPath) {
    $scriptDir = Split-Path -Parent $PSCommandPath
} elseif ($MyInvocation.MyCommand.Path) {
    $scriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
}

$checksumsFile = $null
if ($scriptDir) {
    $candidateChecks = Join-Path $scriptDir 'checksums.txt'
    if (Test-Path -LiteralPath $candidateChecks) {
        $checksumsFile = $candidateChecks
    }
}

# Look up the expected SHA-256 for this asset in checksums.txt, if listed.
function Get-ExpectedHash {
    param([string]$ChecksFile, [string]$Asset, [string]$Triple)
    if (-not $ChecksFile) { return $null }
    $wantPaths = @($Asset, "$Triple/gk.exe", "$Triple\gk.exe")
    foreach ($line in Get-Content -LiteralPath $ChecksFile) {
        $trimmed = $line.Trim()
        if ($trimmed -eq '' -or $trimmed.StartsWith('#')) { continue }
        $fields = $trimmed -split '\s+', 2
        if ($fields.Count -lt 2) { continue }
        $hash = $fields[0]
        $path = $fields[1].TrimStart('*').Trim()
        if ($wantPaths -contains $path) { return $hash.ToLowerInvariant() }
    }
    return $null
}

# Verify a file against checksums.txt, ONLY if an entry exists.
function Confirm-Checksum {
    param([string]$File, [string]$ChecksFile, [string]$Asset, [string]$Triple)
    $expected = Get-ExpectedHash -ChecksFile $ChecksFile -Asset $Asset -Triple $Triple
    if (-not $expected) { return }
    $actual = (Get-FileHash -LiteralPath $File -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        Die "checksum mismatch for $Asset (expected $expected, got $actual)."
    }
    Write-Host "install.ps1: checksum verified for $Asset"
}

# Stage into a temp file first.
$tmp = [System.IO.Path]::GetTempFileName()
try {
    $vendored = $null
    if ($scriptDir) {
        # bin\ sits beside install\ at the repo root, i.e. one level up.
        $candidate = Join-Path $scriptDir "..\bin\$triple\gk.exe"
        if (Test-Path -LiteralPath $candidate) {
            $vendored = (Resolve-Path -LiteralPath $candidate).Path
        }
    }

    if ($vendored) {
        Write-Host "install.ps1: using vendored binary $vendored"
        Copy-Item -LiteralPath $vendored -Destination $tmp -Force
    } else {
        $url = "$releaseBase/$asset"
        Write-Host "install.ps1: downloading $url"
        try {
            Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing
        } catch {
            Die "download failed: $url (set GK_RELEASE_BASE, or vendor bin\$triple\gk.exe for air-gapped install)."
        }
        if ((Get-Item -LiteralPath $tmp).Length -le 0) {
            Die "downloaded file is empty: $url"
        }
    }

    Confirm-Checksum -File $tmp -ChecksFile $checksumsFile -Asset $asset -Triple $triple

    if (-not (Test-Path -LiteralPath $prefix)) {
        New-Item -ItemType Directory -Path $prefix -Force | Out-Null
    }
    $dest = Join-Path $prefix 'gk.exe'
    Move-Item -LiteralPath $tmp -Destination $dest -Force
    $tmp = $null

    Write-Host "install.ps1: installed gk to $dest"
} finally {
    if ($tmp -and (Test-Path -LiteralPath $tmp)) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

# PATH guidance.
$pathEntries = ($env:Path -split ';') | ForEach-Object { $_.TrimEnd('\') }
if ($pathEntries -contains $prefix.TrimEnd('\')) {
    Write-Host "install.ps1: $prefix is already on your PATH. Run: gk version"
} else {
    Write-Host "install.ps1: add $prefix to your PATH, e.g.:"
    Write-Host "    setx PATH `"$prefix;`$env:PATH`""
    Write-Host "install.ps1: open a new shell, then run: gk version"
}
