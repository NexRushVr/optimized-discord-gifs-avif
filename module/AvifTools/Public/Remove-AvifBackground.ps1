function Remove-AvifBackground {
<#
.SYNOPSIS
    Remove the background from AVIF images / animations, producing transparent AVIF (or PNG).

.DESCRIPTION
    Two strategies:
      * Color keying (ffmpeg colorkey/chromakey) for green/blue-screen or solid-color
        backgrounds — fast, no extra dependencies beyond ffmpeg + ImageMagick.
      * AI matting (rembg) for arbitrary backgrounds — needs the 'rembg' CLI on PATH
        (or a .venv next to the module, or $env:REMBG_EXE).

    In 'Auto' mode it uses rembg if available, otherwise falls back to color keying.
    Handles both still and animated AVIF. Runs on Windows PowerShell 5.1 and PowerShell 7+
    on macOS / Linux.

.PARAMETER Mode
    Auto (default) | GreenScreen (force color key) | AI (force rembg).

.PARAMETER InputDir
    Folder containing .avif files. Default: current directory.

.PARAMETER OutputDir
    Where cutouts are written. Default: 'avif-cutout'.

.PARAMETER Color
    For color keying: 'auto' (sample a pixel) or a hex like '#00FF00'. Default 'auto'.

.PARAMETER Fuzz
    Color match tolerance 0-100 (higher = more aggressive). Default 6.

.EXAMPLE
    Remove-AvifBackground -Mode GreenScreen -Color '#00FF00'
    Key out a green screen from every .avif in the current folder.

.EXAMPLE
    remove-avif-bg -Mode AI
    AI matting (rembg) for arbitrary backgrounds.
#>
    [CmdletBinding(SupportsShouldProcess = $true)]
    param(
        [ValidateSet('Auto', 'GreenScreen', 'AI')]
        [string]$Mode = 'Auto',

        [string]$InputDir = '.',
        [string]$OutputDir = 'avif-cutout',
        [switch]$Recurse,

        [string]$Color = 'auto',
        [ValidateRange(0, 100)]
        [int]$Fuzz = 6,
        [int]$SampleX = 0,
        [int]$SampleY = 0,
        [ValidateSet('colorkey', 'chromakey')]
        [string]$Keyer = 'colorkey',
        [ValidateRange(0, 1)]
        [double]$Blend = 0.05,
        [switch]$Despill,
        [ValidateSet('green', 'blue')]
        [string]$DespillType = 'green',
        [ValidateRange(0, 1)]
        [double]$DespillMix = 0.5,
        [ValidateRange(0, 1)]
        [double]$DespillExpand = 0.0,

        [ValidateSet('avif', 'png')]
        [string]$OutputFormat = 'avif',

        [string]$Model = 'isnet-general-use',
        [bool]$AlphaMatting = $true,
        [int]$AlphaMattingForegroundThreshold = 220,
        [int]$AlphaMattingBackgroundThreshold = 10,
        [int]$AlphaMattingErodeSize = 5,
        [bool]$PostProcessMask = $true,
        [switch]$Overwrite,
        [switch]$KeepTemp
    )

    $ErrorActionPreference = 'Stop'
    Assert-AvifTool -Name magick

    $inputRoot = (Resolve-Path -LiteralPath $InputDir).Path
    New-Item -ItemType Directory -Force -Path $OutputDir | Out-Null

    $files = Get-ChildItem -Path $inputRoot -File -Filter *.avif -Recurse:$Recurse
    if (-not $files) {
        Write-Host "No .avif files found in: $inputRoot"
        return
    }

    $rembgExe = $null
    if ($Mode -eq 'AI') { $rembgExe = Resolve-RembgExe }
    elseif ($Mode -eq 'Auto') { $rembgExe = Resolve-RembgExe -AllowMissing }

    $total = 0
    $skipped = 0
    $start = Get-Date
    Write-Host ("Start: {0}" -f $start.ToString('yyyy-MM-dd HH:mm:ss'))

    foreach ($f in $files) {
        $outName = $f.BaseName + '.' + $OutputFormat
        $outPath = Join-Path $OutputDir $outName

        if ((Test-Path -LiteralPath $outPath) -and (-not $Overwrite)) {
            Write-Host "Skipping (exists): $outPath"
            $skipped++
            continue
        }

        if (-not $PSCmdlet.ShouldProcess($f.FullName, "Remove background -> $outPath")) { continue }

        $useAI = switch ($Mode) {
            'AI'   { $true }
            'Auto' { [bool]$rembgExe }
            default { $false }
        }

        if (-not $useAI) {
            Assert-AvifTool -Name ffmpeg
            $vinfo = Get-AvifVideoInfo $f.FullName
            $isAnimated = $false
            if ($vinfo) { $isAnimated = ($vinfo.Frames -gt 1) }
            $tmpKeyed = New-AvifTempPath '.png'
            $mapArgs = @()
            if ($vinfo -and $null -ne $vinfo.Index) {
                $mapArgs = @('-map', ("0:v:{0}" -f $vinfo.Index))
            }
            try {
                if ($Color -eq 'auto') {
                    $keyHex = Get-AvifColorFromPixel $f.FullName $SampleX $SampleY
                }
                else {
                    $keyHex = ConvertTo-AvifHexColor $Color
                }
                $similarity = [Math]::Round(($Fuzz / 100.0), 3)
                $keyFilter = ("{0}=0x{1}:{2}:{3}" -f $Keyer, $keyHex, $similarity, $Blend)
                if ($Despill) {
                    $keyFilter += (",despill=type={0}:mix={1}:expand={2}" -f $DespillType, $DespillMix, $DespillExpand)
                }
                if ($isAnimated) {
                    if ($OutputFormat -ne 'avif') {
                        $seqDir = Join-Path $OutputDir ($f.BaseName + '_frames')
                        New-Item -ItemType Directory -Force -Path $seqDir | Out-Null
                        $seqPattern = Join-Path $seqDir 'frame_%06d.png'
                        & ffmpeg -y -hide_banner -loglevel error -i $f.FullName @mapArgs -vf $keyFilter -vsync 0 $seqPattern
                        if ($LASTEXITCODE -ne 0) { throw "ffmpeg colorkey failed for: $($f.Name)" }
                    }
                    else {
                        & ffmpeg -y -hide_banner -loglevel error -i $f.FullName @mapArgs -vf $keyFilter `
                            -pix_fmt yuva420p -c:v libsvtav1 -crf 28 -preset 6 $outPath
                        if ($LASTEXITCODE -ne 0) { throw "ffmpeg colorkey failed for: $($f.Name)" }
                    }
                }
                else {
                    & ffmpeg -y -hide_banner -loglevel error -i $f.FullName @mapArgs -vf $keyFilter -frames:v 1 $tmpKeyed
                    if ($LASTEXITCODE -ne 0) { throw "ffmpeg colorkey failed for: $($f.Name)" }
                    if ($OutputFormat -eq 'avif') {
                        & magick $tmpKeyed $outPath
                        if ($LASTEXITCODE -ne 0) { throw "ImageMagick failed encoding AVIF: $($f.Name)" }
                    }
                    else {
                        Move-Item -Force $tmpKeyed $outPath
                    }
                }
            }
            finally {
                if (-not $KeepTemp) { Remove-Item -ErrorAction SilentlyContinue -Force $tmpKeyed }
            }
        }
        else {
            $tmpIn = New-AvifTempPath '.png'
            $tmpOut = New-AvifTempPath '.png'
            try {
                $rembgArgs = @('-m', $Model)
                if ($AlphaMatting) {
                    $rembgArgs += @('-a', '-af', $AlphaMattingForegroundThreshold, '-ab', $AlphaMattingBackgroundThreshold, '-ae', $AlphaMattingErodeSize)
                }
                if ($PostProcessMask) { $rembgArgs += '-ppm' }

                $vinfo = Get-AvifVideoInfo $f.FullName
                $isAnimated = $false
                $fpsText = $null
                $mapArgs = @()
                if ($vinfo) {
                    $isAnimated = ($vinfo.Frames -gt 1)
                    $fpsText = $vinfo.FpsText
                    if ($null -ne $vinfo.Index) { $mapArgs = @('-map', ("0:v:{0}" -f $vinfo.Index)) }
                }

                if (-not $isAnimated) {
                    & magick $f.FullName $tmpIn
                    if ($LASTEXITCODE -ne 0) { throw "ImageMagick failed converting input: $($f.Name)" }
                    & $rembgExe i @rembgArgs $tmpIn $tmpOut
                    if ($LASTEXITCODE -ne 0) { throw "rembg failed for: $($f.Name)" }
                    if ($OutputFormat -eq 'avif') {
                        & magick $tmpOut $outPath
                        if ($LASTEXITCODE -ne 0) { throw "ImageMagick failed encoding AVIF: $($f.Name)" }
                    }
                    else {
                        Move-Item -Force $tmpOut $outPath
                    }
                }
                else {
                    $tmpDirIn = Join-Path ([System.IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N') + '_in')
                    $tmpDirOut = Join-Path ([System.IO.Path]::GetTempPath()) ([Guid]::NewGuid().ToString('N') + '_out')
                    New-Item -ItemType Directory -Force -Path $tmpDirIn, $tmpDirOut | Out-Null

                    $patternIn = Join-Path $tmpDirIn 'frame_%06d.png'
                    & ffmpeg -y -hide_banner -loglevel error -i $f.FullName @mapArgs -vsync 0 $patternIn
                    if ($LASTEXITCODE -ne 0) { throw "ffmpeg frame extract failed for: $($f.Name)" }

                    & $rembgExe p @rembgArgs $tmpDirIn $tmpDirOut
                    if ($LASTEXITCODE -ne 0) { throw "rembg batch failed for: $($f.Name)" }

                    if ($OutputFormat -ne 'avif') {
                        $seqDir = Join-Path $OutputDir ($f.BaseName + '_frames')
                        New-Item -ItemType Directory -Force -Path $seqDir | Out-Null
                        Copy-Item -Force -Path (Join-Path $tmpDirOut '*.png') -Destination $seqDir
                    }
                    else {
                        $patternOut = Join-Path $tmpDirOut 'frame_%06d.png'
                        $fpsArg = if ($fpsText) { @('-framerate', $fpsText) } else { @() }
                        & ffmpeg -y -hide_banner -loglevel error @fpsArg -i $patternOut `
                            -pix_fmt yuva420p -c:v libsvtav1 -crf 28 -preset 6 $outPath
                        if ($LASTEXITCODE -ne 0) { throw "ffmpeg encode failed for: $($f.Name)" }
                    }

                    if (-not $KeepTemp) {
                        Remove-Item -ErrorAction SilentlyContinue -Force -Recurse $tmpDirIn, $tmpDirOut
                    }
                }
            }
            finally {
                if (-not $KeepTemp) { Remove-Item -ErrorAction SilentlyContinue -Force $tmpIn, $tmpOut }
            }
        }

        $total++
    }

    $elapsed = [int]((Get-Date) - $start).TotalSeconds
    Write-Host ("End:   {0}" -f (Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))
    Write-Host ("Elapsed: {0}" -f (Format-AvifDuration $elapsed))
    Write-Host ("Files processed: {0} (skipped {1})" -f $total, $skipped)
    Write-Host ("Output dir: {0}" -f (Resolve-Path -LiteralPath $OutputDir).Path)
}
