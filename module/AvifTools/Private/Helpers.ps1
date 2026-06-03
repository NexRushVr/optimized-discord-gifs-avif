# Internal helpers shared by the public AvifTools cmdlets.
# Cross-platform: Windows PowerShell 5.1 and PowerShell 7+ on macOS / Linux.

function Assert-AvifTool {
    param([Parameter(Mandatory)][string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required tool '$Name' was not found on PATH. See the README 'Requirements' section for install steps."
    }
}

function Format-AvifDuration {
    param([int]$Seconds)
    $h = [int]($Seconds / 3600)
    $m = [int](($Seconds % 3600) / 60)
    $s = [int]($Seconds % 60)
    return '{0:D2}:{1:D2}:{2:D2}' -f $h, $m, $s
}

function New-AvifTempPath {
    param([string]$Extension)
    $name = [Guid]::NewGuid().ToString('N') + $Extension
    return (Join-Path ([System.IO.Path]::GetTempPath()) $name)
}

function ConvertTo-AvifHexColor {
    param([string]$Color)
    $hex = $Color.Trim()
    if ($hex.StartsWith('#')) { $hex = $hex.Substring(1) }
    if ($hex.Length -ne 6 -or ($hex -notmatch '^[0-9a-fA-F]{6}$')) {
        throw "Color must be a 6-digit hex value like #00FF00."
    }
    return $hex.ToLowerInvariant()
}

function Get-AvifColorFromPixel {
    param([string]$PathToFile, [int]$X, [int]$Y)
    $hex = & magick $PathToFile -format ("%[hex:p{0,0}]" -f $X, $Y) info:
    if ($LASTEXITCODE -ne 0 -or -not $hex) { throw "Failed to sample color from: $PathToFile" }
    $hex = $hex.Trim().TrimStart('#')
    if ($hex.Length -ge 6) { return $hex.Substring(0, 6).ToLowerInvariant() }
    throw "Unexpected color format from ImageMagick: $hex"
}

function Resolve-RembgExe {
    [CmdletBinding()]
    param([switch]$AllowMissing)

    if ($env:REMBG_EXE -and (Test-Path -LiteralPath $env:REMBG_EXE)) {
        return $env:REMBG_EXE
    }
    $cmd = Get-Command rembg -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }

    # Look for a local virtualenv next to the module — layout differs per OS.
    $venvCandidates = @(
        (Join-Path $PSScriptRoot '..\.venv\Scripts\rembg.exe'),  # Windows
        (Join-Path $PSScriptRoot '..\.venv\bin\rembg')           # macOS / Linux
    )
    foreach ($candidate in $venvCandidates) {
        if (Test-Path -LiteralPath $candidate) { return (Resolve-Path -LiteralPath $candidate).Path }
    }

    if ($AllowMissing) { return $null }
    throw @"
rembg CLI not found. Install it with Python 3.10+ and put it on PATH, or set `$env:REMBG_EXE.
Example:
  pip install --user "rembg[cpu,cli]"
"@
}

function Get-AvifVideoInfo {
    param([string]$PathToFile)
    Assert-AvifTool -Name ffprobe
    $json = & ffprobe -hide_banner -loglevel error `
        -show_entries stream=index,codec_type,avg_frame_rate,r_frame_rate,nb_frames `
        -show_entries format=duration `
        -of json $PathToFile
    if ($LASTEXITCODE -ne 0 -or -not $json) { throw "ffprobe failed for: $PathToFile" }
    $info = $json | ConvertFrom-Json
    $streams = @($info.streams | Where-Object { $_.codec_type -eq 'video' })
    if (-not $streams) { return $null }

    $best = $null
    foreach ($s in $streams) {
        $nb = 0
        if ($s.nb_frames) { [void][int]::TryParse($s.nb_frames, [ref]$nb) }
        if (-not $best -or $nb -gt $best.nb_frames) {
            $best = [pscustomobject]@{
                index          = $s.index
                nb_frames      = $nb
                avg_frame_rate = $s.avg_frame_rate
                r_frame_rate   = $s.r_frame_rate
            }
        }
    }

    $fpsText = if ($best.avg_frame_rate -and $best.avg_frame_rate -ne '0/0') { $best.avg_frame_rate } else { $best.r_frame_rate }
    return [pscustomobject]@{
        Index   = $best.index
        Frames  = $best.nb_frames
        FpsText = $fpsText
    }
}
