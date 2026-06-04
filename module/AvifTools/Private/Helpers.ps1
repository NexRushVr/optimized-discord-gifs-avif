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

function ConvertTo-AvifDouble {
    # Culture-invariant parse: ffprobe always emits '.' decimals, so don't let a
    # comma-decimal locale mangle durations/frame rates.
    param([string]$Text)
    $v = 0.0
    if ([double]::TryParse($Text, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$v)) { return $v }
    return 0.0
}

function ConvertTo-AvifFps {
    # Accept ffprobe frame-rate forms: "60/1", "30000/1001", or a bare number.
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text) -or $Text -eq '0/0' -or $Text -eq 'N/A') { return 0.0 }
    if ($Text -match '^\s*([0-9]+(?:\.[0-9]+)?)\s*/\s*([0-9]+(?:\.[0-9]+)?)\s*$') {
        $n = ConvertTo-AvifDouble $Matches[1]
        $d = ConvertTo-AvifDouble $Matches[2]
        if ($d -eq 0) { return 0.0 }
        return $n / $d
    }
    return (ConvertTo-AvifDouble $Text)
}

function Get-AvifEvenWidth {
    # Floor to an even integer >= 2 (yuv420p / libsvtav1 require even dimensions).
    param([double]$Value)
    $i = [int][math]::Floor($Value)
    if ($i % 2 -ne 0) { $i-- }
    if ($i -lt 2) { $i = 2 }
    return $i
}

function Get-AvifMediaProbe {
    # Lightweight probe for target-size planning: width/height/fps/duration of the
    # first video stream. (Get-AvifVideoInfo is heavier — it counts frames — and is
    # only needed by background removal.)
    param([Parameter(Mandatory)][string]$PathToFile)
    Assert-AvifTool -Name ffprobe
    $json = & ffprobe -hide_banner -loglevel error -select_streams v:0 `
        -show_entries 'stream=width,height,avg_frame_rate,r_frame_rate' `
        -show_entries 'format=duration' -of json $PathToFile 2>$null
    if ($LASTEXITCODE -ne 0 -or -not $json) { throw "ffprobe failed for: $PathToFile" }
    $info = $json | ConvertFrom-Json
    $s = @($info.streams)[0]
    if (-not $s) { throw "No video stream found in: $PathToFile" }

    $fps = ConvertTo-AvifFps $s.avg_frame_rate
    if ($fps -le 0) { $fps = ConvertTo-AvifFps $s.r_frame_rate }
    $dur = ConvertTo-AvifDouble $info.format.duration

    return [pscustomobject]@{
        Width    = [int]$s.width
        Height   = [int]$s.height
        Fps      = $fps
        Duration = $dur
    }
}

function Format-AvifBytes {
    param([double]$Bytes)
    if ($Bytes -ge 1MB) { return ('{0:N2} MB' -f ($Bytes / 1MB)) }
    if ($Bytes -ge 1KB) { return ('{0:N0} KB' -f ($Bytes / 1KB)) }
    return ('{0} B' -f [long]$Bytes)
}

function Write-AvifTargetPlan {
    param([string]$File, [Parameter(Mandatory)]$Plan)
    Write-Host ("Planning: {0}  (target {1}, {2}s clip)" -f $File, (Format-AvifBytes $Plan.TargetBytes), $Plan.DurationSec)
    Write-Host ("  bitrate  -> {0} kbps" -f $Plan.BudgetKbps)
    if ($Plan.Downscaled) {
        Write-Host ("  width    -> {0}x{1}  (from {2}x{3})" -f $Plan.PlanWidth, $Plan.PlanHeight, $Plan.StartWidth, $Plan.StartHeight)
    }
    else {
        Write-Host ("  width    -> keep {0}x{1}" -f $Plan.PlanWidth, $Plan.PlanHeight)
    }
    if ($Plan.FpsDropped) {
        Write-Host ("  fps      -> {0}  (from {1})" -f $Plan.PlanFps, $Plan.StartFps)
    }
    else {
        Write-Host ("  fps      -> keep {0}" -f $Plan.PlanFps)
    }
    Write-Host ("  est. bpp -> {0}" -f $Plan.EstBpp)
    if ($Plan.Tight) {
        Write-Host "  note     -> budget is tight even at the floors; output may look soft (raise the target, or lower -MinWidth/-MinFps)."
    }
}

function Get-AvifTargetPlan {
<#
    Pure planner for "hit a target file size" mode. Given a byte budget and the
    source's dimensions/fps/duration, decide the bitrate, output resolution, and
    fps that best spend that budget.

    Strategy (matches the chosen lever order — quality, then resolution, then fps):
      1. Quality: the byte budget fixes the bitrate (bitrate x duration = size), so
         we always start by just accepting whatever quality that bitrate buys at the
         source resolution/fps.
      2. Resolution: if that bitrate is spread too thin (bits-per-pixel-per-frame
         below GoodBpp -> it would look soft), downscale so the SAME budget covers
         fewer pixels and sharpens up. Never below MinWidth.
      3. Fps: if it's still thin at the resolution floor, drop fps (down to MinFps).

    Note: downscaling/fps drops here do NOT shrink the file (bitrate is fixed by the
    budget) — they raise quality at the fixed size. The actual byte target is hit by
    the verify-and-correct encode loop in the caller, not here.
#>
    param(
        [Parameter(Mandatory)][double]$TargetBytes,
        [Parameter(Mandatory)][double]$DurationSec,
        [Parameter(Mandatory)][int]$SrcWidth,
        [Parameter(Mandatory)][int]$SrcHeight,
        [Parameter(Mandatory)][double]$SrcFps,
        [int]$RequestFps = 0,            # 0 = follow the source fps
        [int]$MaxWidth = 0,              # 0 = no starting cap (use source width)
        [int]$MinWidth = 480,
        [int]$MinFps = 24,
        [bool]$AllowDownscale = $true,
        [bool]$AllowFpsDrop = $true,
        [double]$GoodBpp = 0.05
    )

    if ($DurationSec -le 0) { throw "Could not determine clip duration; cannot target a size." }
    if ($SrcWidth -le 0 -or $SrcHeight -le 0) { throw "Could not determine clip dimensions; cannot target a size." }

    # Starting point: never exceed the source (upsampling just wastes the budget).
    $srcFpsCeil = [int][math]::Ceiling($SrcFps)
    if ($srcFpsCeil -lt 1) { $srcFpsCeil = 1 }
    $startFps = if ($RequestFps -gt 0) { [math]::Min($RequestFps, $srcFpsCeil) } else { $srcFpsCeil }

    $startW = $SrcWidth
    if ($MaxWidth -gt 0 -and $MaxWidth -lt $startW) { $startW = $MaxWidth }
    $aspect = $SrcHeight / [double]$SrcWidth
    $startW = Get-AvifEvenWidth $startW
    $startH = Get-AvifEvenWidth ($startW * $aspect)

    $budgetKbps = ($TargetBytes * 8.0) / $DurationSec / 1000.0

    $planW = $startW; $planH = $startH; $planFps = $startFps
    $bpp = ($budgetKbps * 1000.0) / ($planW * $planH * $planFps)

    # Lever 2 — resolution.
    if ($bpp -lt $GoodBpp -and $AllowDownscale -and $startW -gt $MinWidth) {
        $desiredPixels = ($budgetKbps * 1000.0) / ($GoodBpp * $planFps)
        $scale = [math]::Sqrt($desiredPixels / ($startW * $startH))
        if ($scale -lt 1) {
            $newW = [math]::Max($MinWidth, [math]::Floor($startW * $scale))
            $newW = [math]::Min($startW, $newW)
            $planW = Get-AvifEvenWidth $newW
            $planH = Get-AvifEvenWidth ($planW * $aspect)
            $bpp = ($budgetKbps * 1000.0) / ($planW * $planH * $planFps)
        }
    }

    # Lever 3 — fps.
    if ($bpp -lt $GoodBpp -and $AllowFpsDrop -and $planFps -gt $MinFps) {
        $needFps = ($budgetKbps * 1000.0) / ($planW * $planH * $GoodBpp)
        $newFps = [math]::Max($MinFps, [math]::Floor($needFps))
        $newFps = [math]::Min($planFps, $newFps)
        $planFps = [int]$newFps
        if ($planFps -lt 1) { $planFps = 1 }
        $bpp = ($budgetKbps * 1000.0) / ($planW * $planH * $planFps)
    }

    return [pscustomobject]@{
        TargetBytes = [long]$TargetBytes
        DurationSec = [math]::Round($DurationSec, 2)
        SrcWidth    = $SrcWidth
        SrcHeight   = $SrcHeight
        SrcFps      = [math]::Round($SrcFps, 2)
        StartWidth  = [int]$startW
        StartHeight = [int]$startH
        StartFps    = [int]$startFps
        PlanWidth   = [int]$planW
        PlanHeight  = [int]$planH
        PlanFps     = [int]$planFps
        BudgetKbps  = [int][math]::Round($budgetKbps)
        EstBpp      = [math]::Round($bpp, 4)
        Downscaled  = ($planW -lt $startW)
        FpsDropped  = ($planFps -lt $startFps)
        Tight       = ($bpp -lt $GoodBpp)
    }
}
