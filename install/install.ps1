<#
.SYNOPSIS
    install.ps1 - install the Gatekeeper `gk` CLI on Windows.

.DESCRIPTION
    irm https://raw.githubusercontent.com/Ninetynine-Systems/gatekeeper-skill/main/install/install.ps1 | iex

    Run it again to update. Environment:
      GK_VERSION       release tag to install, e.g. gk-v1.0.0 (default: latest)
      GK_RELEASE_BASE  URL or local folder holding gk-windows-<arch>.exe and
                       SHA256SUMS, for a mirror or offline copy; overrides GK_VERSION
      PREFIX           install directory (default: $HOME\.local\bin)

    Asset names are a contract with release-gk.yml in the gatekeeper repository.
#>
# The script block keeps these settings out of the caller's session under `iex`.
& {
    Set-StrictMode -Version Latest
    $ErrorActionPreference = 'Stop'
    $ProgressPreference = 'SilentlyContinue'  # the progress bar makes downloads very slow

    $base = 'https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/latest/download'
    if ($env:GK_VERSION) { $base = "https://github.com/Ninetynine-Systems/gatekeeper-skill/releases/download/$env:GK_VERSION" }
    if ($env:GK_RELEASE_BASE) { $base = $env:GK_RELEASE_BASE }
    $prefix = if ($env:PREFIX) { $env:PREFIX } else { Join-Path (Join-Path $HOME '.local') 'bin' }

    # A 32-bit shell on 64-bit Windows reports the real CPU in PROCESSOR_ARCHITEW6432.
    $cpu = if ($env:PROCESSOR_ARCHITEW6432) { $env:PROCESSOR_ARCHITEW6432 } else { $env:PROCESSOR_ARCHITECTURE }
    $arch = switch ($cpu) {
        'AMD64' { 'amd64' }
        'ARM64' { 'arm64' }
        default { throw "install.ps1: unsupported CPU '$cpu'. gk is built for amd64 and arm64." }
    }
    $asset = "gk-windows-$arch.exe"

    function Get-Asset([string]$Name, [string]$OutFile) {
        if (Test-Path -LiteralPath $base -PathType Container) {
            Copy-Item -LiteralPath (Join-Path $base $Name) -Destination $OutFile
        } else {
            Invoke-WebRequest -Uri "$base/$Name" -OutFile $OutFile -UseBasicParsing
        }
    }

    $tmp = Join-Path ([IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $tmp | Out-Null
    try {
        Write-Host "install.ps1: downloading $base/$asset"
        $exe = Join-Path $tmp 'gk.exe'
        $sums = Join-Path $tmp 'SHA256SUMS'
        Get-Asset $asset $exe
        Get-Asset 'SHA256SUMS' $sums

        $want = $null
        foreach ($line in Get-Content -LiteralPath $sums) {
            $hash, $name = $line.Trim() -split '\s+', 2
            if ($name -and $name.TrimStart('*') -eq $asset) { $want = $hash; break }
        }
        if (-not $want) { throw "install.ps1: SHA256SUMS has no entry for $asset; nothing was installed." }
        $got = (Get-FileHash -LiteralPath $exe -Algorithm SHA256).Hash
        if ($got -ne $want) { throw "install.ps1: checksum mismatch for $asset; nothing was installed." }

        New-Item -ItemType Directory -Path $prefix -Force | Out-Null
        $dest = Join-Path $prefix 'gk.exe'
        Move-Item -LiteralPath $exe -Destination $dest -Force
        Write-Host "install.ps1: installed gk to $dest"
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    if (($env:Path -split ';' | ForEach-Object { $_.TrimEnd('\') }) -notcontains $prefix.TrimEnd('\')) {
        Write-Host 'install.ps1: add it to your PATH, then open a new shell:'
        Write-Host "    [Environment]::SetEnvironmentVariable('Path', '$prefix;' + [Environment]::GetEnvironmentVariable('Path', 'User'), 'User')"
    }
}
