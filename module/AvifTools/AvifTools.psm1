# AvifTools module root.
# Dot-sources private helpers and public cmdlets, then exports the public surface.

$ErrorActionPreference = 'Stop'

# Private helpers (not exported).
Get-ChildItem -Path (Join-Path $PSScriptRoot 'Private') -Filter '*.ps1' -ErrorAction SilentlyContinue |
    ForEach-Object { . $_.FullName }

# Public cmdlets.
$public = @(Get-ChildItem -Path (Join-Path $PSScriptRoot 'Public') -Filter '*.ps1' -ErrorAction SilentlyContinue)
foreach ($file in $public) { . $file.FullName }

# Friendly aliases matching the original profile commands.
Set-Alias -Name avifconvert    -Value Convert-ToAvif
Set-Alias -Name remove-avif-bg -Value Remove-AvifBackground

Export-ModuleMember -Function $public.BaseName -Alias 'avifconvert', 'remove-avif-bg'
