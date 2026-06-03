# Changelog

All notable changes to this project are documented here.

## [0.1.0] - 2026-06-03

Initial release.

### Added
- `Convert-ToAvif` / `avifconvert` — batch video → animated AVIF via ffmpeg + SVT-AV1,
  with `-Crf`, `-Fps`, `-Preset`, `-MaxWidth`, `-Recurse`, and `-Force` options.
- `Remove-AvifBackground` / `remove-avif-bg` — background removal for AVIF via color
  keying (green/blue screen) or AI matting (`rembg`); handles stills and animations.
- Cross-platform PowerShell module `AvifTools` (Windows PowerShell 5.1 and PowerShell 7+
  on macOS/Linux), PSGallery-ready manifest.
- Native bash CLIs (`bin/avifconvert`, `bin/remove-avif-bg`) for macOS/Linux.
- One-line installers `install.ps1` and `install.sh`.

### Improved over the original scripts
- `avifconvert` now forwards arguments (the original profile function ignored them),
  accepts file/dir/pipeline input, and adds `-MaxWidth` downscaling.
- Background removal uses cross-platform temp paths and venv resolution
  (`.venv/bin/rembg` on macOS/Linux, `.venv/Scripts/rembg.exe` on Windows).
