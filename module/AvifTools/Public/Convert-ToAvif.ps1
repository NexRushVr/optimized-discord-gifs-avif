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
    SVT-AV1 speed/quality tradeoff. 0 = slowest/best ... 12 = fastest/worst.
    Default 4. 6-8 is a good balance for batches.

.PARAMETER MaxWidth
    Optional: downscale so width never exceeds this many pixels (keeps aspect ratio,
    height rounded to an even number). Great for shrinking large captures.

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
        [switch]$Recurse,
        [switch]$Force
    )

    begin {
        $ErrorActionPreference = 'Stop'
        Assert-AvifTool -Name ffmpeg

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

            if ((Test-Path -LiteralPath $out) -and (-not $Force)) {
                Write-Host "Skipping (already exists): $out"
                $script:__avifSkipped++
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
            & ffmpeg -y -hide_banner -loglevel error `
                -i $f.FullName `
                -an `
                -vf $vf `
                -c:v libsvtav1 `
                -preset $Preset `
                -crf $Crf -b:v 0 `
                -svtav1-params "tune=0:fast-decode=1" `
                $out

            if ($LASTEXITCODE -ne 0) { throw "ffmpeg failed converting: $($f.Name)" }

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
