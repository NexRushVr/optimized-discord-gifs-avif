# Internal helpers shared by the public AvifTools cmdlets.
# Cross-platform: Windows PowerShell 5.1 and PowerShell 7+ on macOS / Linux.

function Assert-AvifTool {
    param([Parameter(Mandatory)][string]$Name)
    if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
        throw "Required tool '$Name' was not found on PATH. See the README 'Requirements' section for install steps."
    }
}

function Invoke-AvifNative {
<#
    Run a native command (ffmpeg/magick/rembg), capturing stderr to a temp file.
    Why: encoders like SVT-AV1 print a banner to stderr regardless of -loglevel.
    Under $ErrorActionPreference='Stop', if that stderr is captured or redirected
    (e.g. `avifconvert *> log.txt`, or running under CI), Windows PowerShell wraps
    it as a terminating NativeCommandError even on a successful exit. Redirecting
    stderr to a file sidesteps that; we judge success by the exit code and only
    surface stderr when the command actually fails.

    NOTE: this uses $args (no param block) on purpose. A declared/advanced-function
    parameter list would try to bind tool flags like -i / -y as its own parameters
    (e.g. -i is ambiguous with -InformationAction), breaking the call.
#>
    if ($args.Count -lt 1) { throw "Invoke-AvifNative: no command specified." }
    $exe = $args[0]
    $rest = if ($args.Count -gt 1) { $args[1..($args.Count - 1)] } else { @() }
    $errFile = New-AvifTempPath '.log'
    # Drop to Continue around the native call: with EAP=Stop, redirecting/observing
    # native stderr makes PowerShell raise a terminating NativeCommandError even on
    # success. We rely on $LASTEXITCODE for real failure detection instead.
    $prevEap = $ErrorActionPreference
    $ErrorActionPreference = 'Continue'
    try {
        & $exe @rest 2>$errFile
        $code = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $prevEap
    }
    try {
        if ($code -ne 0) {
            $msg = Get-Content -LiteralPath $errFile -Raw -ErrorAction SilentlyContinue
            throw ("{0} failed (exit {1}).`n{2}" -f $exe, $code, $msg)
        }
    }
    finally {
        Remove-Item -LiteralPath $errFile -Force -ErrorAction SilentlyContinue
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
    # Build the literal ImageMagick token directly. (Do NOT use -f here: it would
    # treat the {x,y} braces as a .NET format placeholder and drop $Y.)
    $fmt = '%[hex:p{' + $X + ',' + $Y + '}]'
    $hex = & magick $PathToFile -format $fmt info: 2>$null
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
        -of json $PathToFile 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $json) { throw "ffprobe failed for: $PathToFile" }
    $info = $json | ConvertFrom-Json
    $streams = @($info.streams | Where-Object { $_.codec_type -eq 'video' })
    if (-not $streams) { return $null }

    $best = $null
    foreach ($s in $streams) {
        $nb = 0
        if ($s.nb_frames -and $s.nb_frames -ne 'N/A') { [void][int]::TryParse($s.nb_frames, [ref]$nb) }
        # AVIF/AV1 frequently report nb_frames=N/A. Count decoded frames so an
        # animated clip isn't mistaken for a single still.
        if ($nb -le 1) {
            $rc = & ffprobe -v error -select_streams ("v:{0}" -f $s.index) -count_frames `
                -show_entries stream=nb_read_frames -of csv=p=0 $PathToFile 2>$null
            $parsed = 0
            if ($rc -and [int]::TryParse(($rc | Select-Object -First 1), [ref]$parsed) -and $parsed -gt $nb) { $nb = $parsed }
        }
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
