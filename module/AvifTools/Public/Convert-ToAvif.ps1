function Convert-ToAvif {
<#
.SYNOPSIS
    Batch-encode videos (mp4/mov/mkv/webm) to small, animated AVIF files using SVT-AV1.

.DESCRIPTION
    Wraps ffmpeg + libsvtav1 to turn videos into AVIF — a modern format that Discord,
    browsers, and chat apps render inline as silent looping animations at a fraction of
    the size of a GIF. CPU-encoded with SVT-AV1, so it works on any machine with ffmpeg
    (no GPU / NVENC AV1 required).

    Runs on Windows PowerShell 5.1 and PowerShell 7+ on macOS / Linux.

.PARAMETER Path
    File(s) or a directory to convert. Accepts pipeline input and wildcards.
    Defaults to the current directory. When a directory is given, all mp4/mov/mkv/webm
    files inside it are converted (add -Recurse to descend into subfolders).

.PARAMETER OutputDir
    Folder to write .avif files to. Created if missing. Default: 'avif-conversions'.

.PARAMETER Fps
    Output frame rate. Default 60. Lower (e.g. 24/30) for smaller files.

.PARAMETER Crf
    SVT-AV1 quality (QP-like scale, lower = better quality / bigger file).
    Default 18. 24-35 is a common "good enough for chat" range.

.PARAMETER Preset
    SVT-AV1 speed/quality tradeoff. 0 = slowest/best ... 13 = fastest/worst.
    Default 4. 6-8 is a good balance for batches.

.PARAMETER MaxWidth
    Optional: downscale so width never exceeds this many pixels (keeps aspect ratio,
    height rounded to an even number). Great for shrinking large captures.

.PARAMETER TargetSizeMB
    Aim for a specific output size (in MB, 1024-based like Windows Explorer) instead
    of a fixed quality. The tool probes each clip's duration, picks a bitrate to hit
    the budget, and verifies the result — re-encoding once or twice if it overshoots.
    In this mode -Crf is ignored (bitrate is chosen for you). Example: a 25 MB capture
    down to a Discord-friendly 10 with -TargetSizeMB 10.

.PARAMETER Levers
    Which knobs target mode may turn when the byte budget is too tight to look good at
    full resolution/fps. Order is fixed (quality, then resolution, then fps); this just
    toggles which are allowed. Default: Quality, Resolution, Fps (all on). Pass a subset
    to lock the others — e.g. -Levers Quality,Resolution keeps the source fps.
    'Quality' is always implied (the bitrate itself).

.PARAMETER MinWidth
    Resolution floor for target mode: auto-downscaling will not go below this width.
    Default 480. Lower it (e.g. 240) for tiny emotes; raise it to keep clips legible.

.PARAMETER MinFps
    Frame-rate floor for target mode: auto fps reduction will not go below this.
    Default 24.

.PARAMETER Plan
    Target mode only: print the plan (chosen bitrate, resolution, fps, estimated size)
    and stop without encoding. A dry run to check what the tool would do.

.PARAMETER Recurse
    Recurse into subdirectories when Path is a directory.

.PARAMETER Force
    Overwrite existing .avif outputs instead of skipping them.

.EXAMPLE
    Convert-ToAvif
    Convert every video in the current folder with default settings.

.EXAMPLE
    avifconvert -Crf 30 -Fps 30 -MaxWidth 480
    Smaller Discord-friendly clips: 30fps, capped at 480px wide.

.EXAMPLE
    Get-ChildItem *.mov | Convert-ToAvif -OutputDir out -Preset 8
    Convert specific files via the pipeline using a faster preset.

.EXAMPLE
    avifconvert clip.mp4 -TargetSizeMB 10
    Squeeze a clip under a 10 MB upload limit, auto-choosing bitrate (and downscaling
    if needed) to keep it looking as good as the budget allows.

.EXAMPLE
    avifconvert big.mp4 -TargetSizeMB 5 -Levers Quality,Resolution -Plan
    Preview the plan for a 5 MB target that may downscale but must keep the source fps,
    without encoding anything.
#>
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
        [Alias('FullName', 'Input')]
        [string[]]$Path = '.',

        [string]$OutputDir = 'avif-conversions',
        [int]$Fps = 60,
        [int]$Crf = 18,
        [ValidateRange(0, 13)]
        [int]$Preset = 4,
        [int]$MaxWidth = 0,
        [double]$TargetSizeMB = 0,
        [ValidateSet('Quality', 'Resolution', 'Fps')]
        [string[]]$Levers = @('Quality', 'Resolution', 'Fps'),
        [int]$MinWidth = 480,
        [int]$MinFps = 24,
        [switch]$Plan,
        [switch]$Recurse,
        [switch]$Force
    )

    begin {
        $ErrorActionPreference = 'Stop'
        Assert-AvifTool -Name ffmpeg

        if ($TargetSizeMB -gt 0) {
            Assert-AvifTool -Name ffprobe
            if ($PSBoundParameters.ContainsKey('Crf')) {
                Write-Warning ("-Crf is ignored in target-size mode; the bitrate is chosen to hit -TargetSizeMB ({0} MB)." -f $TargetSizeMB)
            }
        }

        New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
        $resolvedOut = (Resolve-Path -LiteralPath $OutputDir).Path

        $overallStart = Get-Date
        Write-Host ("Start: {0}" -f $overallStart.ToString('yyyy-MM-dd HH:mm:ss'))
        $script:__avifTotal = 0
        $script:__avifSkipped = 0

        $videoExt = '^\.(mp4|mov|mkv|webm)$'

        # Collect inputs from each Path entry (file, glob, or directory).
        $script:__avifInputs = [System.Collections.Generic.List[System.IO.FileInfo]]::new()
    }

    process {
        foreach ($p in $Path) {
            $items = Get-Item -Path $p -ErrorAction SilentlyContinue
            if (-not $items) {
                Write-Warning "Not found: $p"
                continue
            }
            foreach ($item in $items) {
                if ($item.PSIsContainer) {
                    Get-ChildItem -LiteralPath $item.FullName -File -Recurse:$Recurse |
                        Where-Object { $_.Extension -match $videoExt } |
                        ForEach-Object { $script:__avifInputs.Add($_) }
                }
                elseif ($item.Extension -match $videoExt) {
                    $script:__avifInputs.Add([System.IO.FileInfo]$item.FullName)
                }
                else {
                    Write-Warning "Skipping unsupported file: $($item.Name)"
                }
            }
        }
    }

    end {
        if ($script:__avifInputs.Count -eq 0) {
            Write-Host "No mp4/mov/mkv/webm files found."
            return
        }

        foreach ($f in $script:__avifInputs) {
            $base = [System.IO.Path]::GetFileNameWithoutExtension($f.Name)
            $out = Join-Path $resolvedOut ($base + '.avif')

            if ((Test-Path -LiteralPath $out) -and (-not $Force) -and (-not $Plan)) {
                Write-Host "Skipping (already exists): $out"
                $script:__avifSkipped++
                continue
            }

            # ---- Target-size mode: plan bitrate/resolution/fps, then verify & correct. ----
            if ($TargetSizeMB -gt 0) {
                $targetBytes = $TargetSizeMB * 1MB
                $probe = Get-AvifMediaProbe $f.FullName
                $requestFps = if ($PSBoundParameters.ContainsKey('Fps')) { $Fps } else { 0 }
                $targetPlan = Get-AvifTargetPlan -TargetBytes $targetBytes -DurationSec $probe.Duration `
                    -SrcWidth $probe.Width -SrcHeight $probe.Height -SrcFps $probe.Fps `
                    -RequestFps $requestFps -MaxWidth $MaxWidth -MinWidth $MinWidth -MinFps $MinFps `
                    -AllowDownscale ($Levers -contains 'Resolution') -AllowFpsDrop ($Levers -contains 'Fps')

                Write-AvifTargetPlan -File $f.Name -Plan $targetPlan
                if ($Plan) { continue }

                $fileStart = Get-Date
                $vf = "fps=$($targetPlan.PlanFps),scale='min($($targetPlan.PlanWidth),iw)':-2,format=yuv420p"

                # Single-pass ABR, then re-encode if it overshoots. SVT-AV1's rate
                # control can run ~10-25% over the requested bitrate on busy content,
                # so we measure the actual size and correct using this clip's own
                # bytes-per-kbps (aiming a hair under target for container headroom).
                $aimBytes = $targetBytes * 0.96
                $reqKbps = [int][math]::Max(1, [math]::Round($targetPlan.BudgetKbps * 0.95))
                $actual = 0
                for ($attempt = 1; $attempt -le 3; $attempt++) {
                    Invoke-AvifNative ffmpeg -y -hide_banner -loglevel error `
                        -i $f.FullName -an -vf $vf `
                        '-c:v' libsvtav1 -preset $Preset '-b:v' ("{0}k" -f $reqKbps) `
                        -svtav1-params "tune=0:fast-decode=1" $out
                    $actual = (Get-Item -LiteralPath $out).Length
                    if ($actual -le $targetBytes) { break }
                    $efficiency = $actual / $reqKbps   # bytes per kbps for this clip
                    $reqKbps = [int][math]::Max(1, [math]::Round($aimBytes / $efficiency))
                    Write-Host ("  got {0} (exceeds target); re-encoding at {1} kbps" -f (Format-AvifBytes $actual), $reqKbps)
                }

                $elapsed = [int]((Get-Date) - $fileStart).TotalSeconds
                $verdict = if ($actual -le $targetBytes) { 'under' } else { 'OVER' }
                Write-Host ("Finished: {0} -> {1} ({2} {3} target, elapsed {4})" -f `
                        $out, (Format-AvifBytes $actual), $verdict, (Format-AvifBytes $targetBytes), (Format-AvifDuration $elapsed))
                if ($actual -gt $targetBytes) {
                    Write-Warning ("Could not get under {0} after 3 attempts (smallest {1}). Lower -MinWidth/-MinFps, allow more -Levers, or raise the target." -f (Format-AvifBytes $targetBytes), (Format-AvifBytes $actual))
                }
                $script:__avifTotal++
                continue
            }

            $fileStart = Get-Date
            Write-Host ("Converting: {0} -> {1}" -f $f.Name, $out)

            # Build the video filter chain.
            $vf = "fps=$Fps"
            if ($MaxWidth -gt 0) {
                # Only downscale (never upscale); keep aspect, force even height.
                $vf += ",scale='min($MaxWidth,iw)':-2"
            }
            $vf += ",format=yuv420p"

            # CPU encode with SVT-AV1 (works without GPU AV1 support).
            Invoke-AvifNative ffmpeg -y -hide_banner -loglevel error `
                -i $f.FullName `
                -an `
                -vf $vf `
                '-c:v' libsvtav1 `
                -preset $Preset `
                -crf $Crf '-b:v' 0 `
                -svtav1-params "tune=0:fast-decode=1" `
                $out

            $elapsed = [int]((Get-Date) - $fileStart).TotalSeconds
            Write-Host ("Finished: {0} (elapsed {1})" -f $out, (Format-AvifDuration $elapsed))
            $script:__avifTotal++
        }

        $totalElapsed = [int]((Get-Date) - $overallStart).TotalSeconds
        Write-Host ("End:   {0}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
        Write-Host ("Total elapsed: {0}" -f (Format-AvifDuration $totalElapsed))
        Write-Host ("Files converted: {0} (skipped {1})" -f $script:__avifTotal, $script:__avifSkipped)
        Write-Host ("Done! Files saved to: {0}" -f $resolvedOut)
    }
}
