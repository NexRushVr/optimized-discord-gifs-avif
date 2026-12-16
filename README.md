# optimized-discord-gifs-avif

[![CI](https://github.com/NexRushVr/optimized-discord-gifs-avif/actions/workflows/ci.yml/badge.svg)](https://github.com/NexRushVr/optimized-discord-gifs-avif/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
![Platforms](https://img.shields.io/badge/platforms-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey)
![Shells](https://img.shields.io/badge/shells-PowerShell%20%7C%20bash-5391FE)

> **AI-assisted:** built with help from AI coding tools.

Turn videos into tiny, crisp, looping **AVIF** clips — the modern replacement for bloated GIFs — and optionally strip their backgrounds. Built around `ffmpeg` + **SVT-AV1**, so it runs on any machine (no GPU required), on **Windows, macOS, and Linux**.

> AVIF plays inline in modern browsers (and many chat apps) as a silent looping animation, at a **fraction of a GIF's size** and far better quality — a 5 MB GIF is often a ~300 KB AVIF. Animated-AVIF support varies by client and version, so check [Compatibility](#compatibility) for where it autoplays today.

```
mp4 / mov / mkv / webm ──▶ avifconvert ──▶ small animated .avif
        transparent cutouts ◀── remove-avif-bg ◀── .avif
```

---

## Demo

**Same 3-second clip, GIF vs. AVIF.** (GitHub animates the GIF below; AVIF won't animate here — that's a GitHub renderer limit, not the file — but the size table is the point.)

![demo clip as GIF](docs/demo/demo.gif)

| Format | Settings | Size | vs. GIF |
|---|---|--:|--:|
| GIF | palette-optimized | **1555 KB** | — |
| AVIF | `-Crf 30 -Fps 30` (chat) | **193 KB** | **8.1× smaller** |
| AVIF | `-Crf 18 -Fps 60` (default/high-q) | **427 KB** | **3.6× smaller** |

*Measured with this repo's `avifconvert` on a `testsrc2` clip (480×270). Real footage with gradients/film grain usually compresses even better.*

**Background removal** (`remove-avif-bg -Mode GreenScreen`) — green keyed out to transparent AVIF:

| Before | After |
|---|---|
| ![green screen before](docs/demo/before.png) | ![transparent after](docs/demo/after.png) |

---

## Why AVIF instead of GIF?

| | GIF | AVIF (this tool) |
|---|---|---|
| Colors | 256 max (banding) | Full 8-bit+, no banding |
| File size | Huge | Often **5–20× smaller** |
| Alpha / transparency | 1-bit, jagged | Smooth alpha channel |
| Discord / browser inline playback | ✅ | ✅ |
| Encoder | — | SVT-AV1 (CPU, fast, no GPU needed) |

If you share reaction clips, emotes, screen captures, or green-screen overlays, AVIF gives you the same "drop it in chat and it just plays" experience with dramatically smaller files.

---

## What's in the box

Two commands, available both as a **PowerShell module** (cross-platform) and as **native bash scripts** (macOS / Linux):

| Command | What it does |
|---|---|
| **`avifconvert`** (`Convert-ToAvif`) | Batch-encode videos to animated AVIF with SVT-AV1. Quality, fps, speed, and max-width controls. |
| **`remove-avif-bg`** (`Remove-AvifBackground`) | Remove backgrounds from AVIF → transparent AVIF/PNG. Color-key (green screen) **or** AI matting via `rembg`. Handles stills and animations. |

---

## Requirements

| Tool | Needed for | Install |
|---|---|---|
| **ffmpeg** (with `libsvtav1`) | everything | macOS: `brew install ffmpeg` · Windows: `winget install Gyan.FFmpeg` · Linux: distro package |
| **ImageMagick** (`magick`) | `remove-avif-bg` | macOS: `brew install imagemagick` · Windows: `winget install ImageMagick.ImageMagick` |
| **rembg** (optional) | AI background removal | `pip install "rembg[cpu,cli]"` |
| **PowerShell 7+** (optional) | module on macOS/Linux | `brew install powershell` |

Verify your ffmpeg has the AV1 encoder:

```bash
ffmpeg -hide_banner -encoders | grep svtav1     # expect: libsvtav1
```

---

## Install

Pick whichever fits your shell. Both install paths give you the same `avifconvert` / `remove-avif-bg` commands.

### 1. One-line installer

**Windows / PowerShell** (installs the module + wires your profile):

```powershell
irm https://raw.githubusercontent.com/NexRushVr/optimized-discord-gifs-avif/main/install.ps1 | iex
```

**macOS / Linux** (installs the bash CLIs into `~/.local/bin`):

```bash
curl -fsSL https://raw.githubusercontent.com/NexRushVr/optimized-discord-gifs-avif/main/install.sh | bash
```

### 2. Manual / git clone

```bash
git clone https://github.com/NexRushVr/optimized-discord-gifs-avif.git
cd optimized-discord-gifs-avif
```

- **PowerShell:** `Import-Module ./module/AvifTools/AvifTools.psd1`
- **macOS/Linux:** add `bin/` to your PATH, or copy `bin/avifconvert` and `bin/remove-avif-bg` into `~/.local/bin` (`chmod +x` them).

---

## Usage

### Convert videos → AVIF

```powershell
# PowerShell
avifconvert                                  # every video in the current folder, defaults
avifconvert -Crf 30 -Fps 30 -MaxWidth 480    # smaller Discord-friendly clips
avifconvert -Preset 8 -OutputDir out clip.mov
Get-ChildItem *.mov | avifconvert            # pipe specific files
```

```bash
# macOS / Linux
avifconvert                                  # every video in the current folder
avifconvert --crf 30 --fps 30 --max-width 480
avifconvert --preset 8 -o out clip1.mov clip2.mp4
```

**Options**

| PowerShell | bash | Default | Meaning |
|---|---|---|---|
| `-Crf` | `--crf` | 18 | SVT-AV1 quality; lower = better/bigger. 24–35 = "good for chat". |
| `-Fps` | `--fps` | 60 | Output frame rate. |
| `-Preset` | `--preset` | 4 | Speed/quality 0 (best) … 13 (fastest). 6–8 for batches. |
| `-MaxWidth` | `--max-width` | off | Downscale so width ≤ N px (keeps aspect; never upscales). |
| `-OutputDir` | `-o/--out` | `avif-conversions` | Output folder. |
| `-Recurse` | `-r/--recurse` | off | Descend into subfolders. |
| `-Force` | `-f/--force` | off | Overwrite existing outputs. |
| `-TargetSizeMB` | `--target-mb` | off | Aim for ~N MB instead of a fixed quality ([see below](#target-a-file-size)). |
| `-Levers` | `--levers` | all | Knobs target mode may turn: `Quality,Resolution,Fps`. |
| `-MinWidth` | `--min-width` | 480 | Resolution floor for target-mode auto-downscale. |
| `-MinFps` | `--min-fps` | 24 | Frame-rate floor for target-mode auto fps drop. |
| `-Plan` | `--plan` | off | Print the target-mode plan and exit (no encode). |

### Target a file size

Got a 25 MB clip but a 10 MB upload limit? Give a target and let the tool pick the settings:

```powershell
# PowerShell
avifconvert clip.mp4 -TargetSizeMB 10                            # aim for ~10 MB, auto-tune the rest
avifconvert clip.mp4 -TargetSizeMB 5 -Plan                       # just show the plan, don't encode
avifconvert *.mp4    -TargetSizeMB 8 -Levers Quality,Resolution  # may shrink, but keep the fps
```

```bash
# macOS / Linux
avifconvert --target-mb 10 clip.mp4
avifconvert --target-mb 5 --plan clip.mp4
avifconvert --target-mb 8 --levers quality,resolution *.mp4
```

The tool reads each clip's duration, computes the bitrate that fills your byte budget, then **verifies the result and re-encodes once or twice if it overshoots** (SVT-AV1's rate control can run over on busy footage, so the math alone isn't trusted). Because the size is fixed by the budget, spending it on *fewer* pixels looks sharper — so when the budget is tight it turns these knobs, in order:

1. **Quality** — accept the bitrate the budget allows (always first).
2. **Resolution** — downscale so the same bytes cover fewer pixels, down to `-MinWidth` (default 480). This is the underrated lever: a smaller, crisp clip beats a full-size blurry one *at the same file size*.
3. **Fps** — drop the frame rate, down to `-MinFps` (default 24), only if it's still starved at the resolution floor.

Use `-Levers` / `--levers` to pick which knobs it may turn (e.g. keep the source frame rate with `Quality,Resolution`). `-Plan` / `--plan` prints the chosen bitrate, resolution, fps, and estimated size **without encoding** — a dry run to sanity-check before committing.

```text
Planning: clip.mp4  (target 10.00 MB, 12.5s clip)
  bitrate  -> 6710 kbps
  width    -> 1280x720  (from 1920x1080)
  fps      -> keep 60
  est. bpp -> 0.0606
```

> Sizes are MB the way Windows Explorer counts them (1024-based), and the encoder aims a few percent under, so a `-TargetSizeMB 10` file lands safely below a 10 MB limit. In this mode `-Crf` is ignored — the bitrate is chosen for you. Target mode needs `ffprobe` (it ships with ffmpeg).

### Remove backgrounds → transparent AVIF

```powershell
# Green/blue screen (no extra deps) — auto-samples the corner pixel
remove-avif-bg -Mode GreenScreen
remove-avif-bg -Mode GreenScreen -Color '#00FF00' -Fuzz 10 -Despill

# AI matting for arbitrary backgrounds (needs rembg)
remove-avif-bg -Mode AI
```

```bash
remove-avif-bg --mode GreenScreen --color '#00FF00' --fuzz 10 --despill
remove-avif-bg --mode AI
```

`Auto` (default) uses `rembg` if it's installed, otherwise falls back to color keying. Both stills and animated AVIFs are supported.

---

## Adding it to your shell profile

So the commands are always available in new sessions:

**Windows PowerShell** — `notepad $PROFILE`, add:

```powershell
Import-Module AvifTools
```

**macOS / Linux (zsh/bash)** — the bash installer puts the scripts in `~/.local/bin`. If that isn't on your PATH yet, add to `~/.zshrc` or `~/.bashrc`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

---

## How it works

- **Encoding:** `ffmpeg -c:v libsvtav1 -crf <q> -preset <p> -svtav1-params tune=0:fast-decode=1`, with `format=yuv420p` and an optional `scale` filter. Audio is dropped (`-an`) since AVIF is silent.
- **Target size:** `ffprobe` reads the duration; the budget sets the bitrate (`-b:v`); a planner picks resolution/fps from a bits-per-pixel estimate; then a measure-and-correct loop re-encodes (scaling the bitrate by the clip's own bytes-per-kbps) until the file is under target. SVT-AV1 two-pass via `-pass` is intentionally avoided — it produced no usable stats log on current builds and didn't improve accuracy.
- **Color keying:** `ffmpeg` `colorkey`/`chromakey` filters (+ optional `despill`), encoded to AVIF with an alpha channel (`yuva420p`).
- **AI matting:** frames are extracted, run through `rembg`, and re-encoded as an animated AVIF.

---

## Compatibility

Where an **animated** AVIF autoplays inline (as of 2026 — verify for your client/version):

| Target | Animated AVIF inline |
|---|---|
| Chrome / Edge / Firefox | ✅ |
| Safari | ⚠️ recent versions only |
| Discord (web / desktop) | ⚠️ varies by version; may show first frame |
| Discord (mobile) | ⚠️ inconsistent |
| GitHub markdown | ❌ (shows static frame) — commit a PNG/GIF for demos |

If a target doesn't animate AVIF yet, the file still opens/plays in any modern browser. Static AVIF (single frame) support is broader than animated.

## Troubleshooting

- **`Unknown encoder 'libsvtav1'`** — your ffmpeg build lacks SVT-AV1. Reinstall a full build (`brew install ffmpeg`, `winget install Gyan.FFmpeg`).
- **`'magick' not found`** — install ImageMagick (only needed for `remove-avif-bg`).
- **ImageMagick can't write AVIF** — it needs an AVIF delegate (libheif). Check with `magick -list format | grep -i avif` (expect `AVIF  rw`). If missing, install a build with HEIF support (`brew install imagemagick` includes it).
- **AVIF won't preview in Explorer/Finder** — that's an OS thumbnailer gap, not a bad file; it still plays in modern browsers.
- **`rembg` not found in AI mode** — `pip install "rembg[cpu,cli]"`, or set `$env:REMBG_EXE` to its path. First run downloads model weights (needs network) and the install pulls a large ONNX/torch stack.

---

## License

[MIT](LICENSE) © NexRush
