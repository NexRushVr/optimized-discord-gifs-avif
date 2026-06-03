<#
.SYNOPSIS
    One-line installer for AvifTools (Windows PowerShell 5.1 / PowerShell 7+ on any OS).

.DESCRIPTION
    Downloads the AvifTools module into your user module path and imports it in your
    PowerShell profile so `avifconvert` / `remove-avif-bg` work in every new session.

.EXAMPLE
    irm https://raw.githubusercontent.com/NexRushVr/optimized-discord-gifs-avif/main/install.ps1 | iex

.NOTES
    Set -Branch or $env:AVIFTOOLS_BRANCH to install from a non-main branch.
#>
[CmdletBinding()]
param(
    [string]$Branch = $(if ($env:AVIFTOOLS_BRANCH) { $env:AVIFTOOLS_BRANCH } else { 'main' }),
    [switch]$NoProfile
)

$ErrorActionPreference = 'Stop'
$repo = 'NexRushVr/optimized-discord-gifs-avif'
$base = "https://raw.githubusercontent.com/$repo/$Branch/module/AvifTools"

# Module files to fetch (relative to module/AvifTools).
$files = @(
    'AvifTools.psd1',
    'AvifTools.psm1',
    'Private/Helpers.ps1',
    'Public/Convert-ToAvif.ps1',
    'Public/Remove-AvifBackground.ps1'
)

# Pick the user module directory for the running PowerShell edition + OS.
# ($IsWindows is undefined on Windows PowerShell 5.1, where Major is 5.)
if ($IsWindows -or $PSVersionTable.PSVersion.Major -lt 6) {
    $docs = [Environment]::GetFolderPath('MyDocuments')
    $editionDir = if ($PSVersionTable.PSEdition -eq 'Core') { 'PowerShell' } else { 'WindowsPowerShell' }
    $userModuleDir = Join-Path (Join-Path $docs $editionDir) 'Modules'
}
else {
    # PowerShell 7+ on macOS / Linux.
    $userModuleDir = Join-Path $HOME '.local/share/powershell/Modules'
}

$dest = Join-Path $userModuleDir 'AvifTools'
Write-Host "Installing AvifTools -> $dest" -ForegroundColor Cyan

New-Item -ItemType Directory -Force -Path (Join-Path $dest 'Public'), (Join-Path $dest 'Private') | Out-Null
foreach ($f in $files) {
    $url = "$base/$f"
    $target = Join-Path $dest $f
    New-Item -ItemType Directory -Force -Path (Split-Path $target) | Out-Null
    Write-Host "  - $f"
    Invoke-RestMethod -Uri $url -OutFile $target
}

# Wire it into the profile so the commands are always available.
if (-not $NoProfile) {
    $profilePath = $PROFILE.CurrentUserAllHosts
    New-Item -ItemType Directory -Force -Path (Split-Path $profilePath) | Out-Null
    $line = 'Import-Module AvifTools  # avifconvert / remove-avif-bg'
    $existing = if (Test-Path $profilePath) { Get-Content $profilePath -Raw } else { '' }
    if ($existing -notmatch 'Import-Module AvifTools') {
        Add-Content -Path $profilePath -Value "`n$line"
        Write-Host "Added 'Import-Module AvifTools' to $profilePath" -ForegroundColor Green
    }
    else {
        Write-Host "Profile already imports AvifTools." -ForegroundColor DarkGray
    }
}

Import-Module $dest -Force
Write-Host ""
Write-Host "Done. Commands available: avifconvert, remove-avif-bg" -ForegroundColor Green
Write-Host "Try:  avifconvert -Crf 30 -Fps 30 -MaxWidth 480"
Write-Host "(Requires ffmpeg with libsvtav1; remove-avif-bg also needs ImageMagick.)" -ForegroundColor DarkGray
