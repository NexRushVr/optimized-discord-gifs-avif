# Changelog

All notable changes to this project are documented here.

## [0.2.0] - 2026-06-04

### Added
- **Target a file size.** `Convert-ToAvif -TargetSizeMB N` / `avifconvert --target-mb N`
  aims for a specific output size (e.g. fit a 25 MB clip under a 10 MB upload limit).
  It probes each clip's duration, chooses a bitrate, then verifies and re-encodes
  (once or twice) if SVT-AV1's rate control overshoots — so the result reliably lands
  under target.
- Smart levers when the budget is tight, in order: quality → resolution (downscale,
  floor `-MinWidth`/`--min-width`, default 480) → fps (floor `-MinFps`/`--min-fps`,
  default 24). Choose which are allowed with `-Levers`/`--levers`
  (`Quality,Resolution,Fps`).
- `-Plan` / `--plan` dry run: print the chosen bitrate, resolution, fps, and estimated
  size without encoding.

## [0.1.0] - 2026-06-03

Initial release.

### Added
- `Convert-ToAvif` / `avifconvert` — batch video → animated AVIF via ffmpeg + SVT-AV1,
  with `-Crf`, `-Fps`, `-Preset`, `-MaxWidth`, `-Recurse`, and `-Force` options.
- `Remove-AvifBackground` / `remove-avif-bg` — background removal for AVIF via color
  keying (green/blue screen) or AI matting (`rembg`); handles stills and animations.
- Cross-platform PowerShell module `AvifTools` (Windows PowerShell 5.1 and PowerShell 7+
  on macOS/Linux).
- Native bash CLIs (`bin/avifconvert`, `bin/remove-avif-bg`) for macOS/Linux.
- One-line installers `install.ps1` and `install.sh`.

### Improved over the original scripts
- `avifconvert` now forwards arguments (the original profile function ignored them),
  accepts file/dir/pipeline input, and adds `-MaxWidth` downscaling.
- Background removal uses cross-platform temp paths and venv resolution
  (`.venv/bin/rembg` on macOS/Linux, `.venv/Scripts/rembg.exe` on Windows).
