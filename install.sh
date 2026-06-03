#!/usr/bin/env bash
# One-line installer for the avifconvert / remove-avif-bg CLIs (macOS / Linux).
#
#   curl -fsSL https://raw.githubusercontent.com/NexRushVr/optimized-discord-gifs-avif/main/install.sh | bash
#
# Installs the two bash scripts into ~/.local/bin and tells you how to add it to PATH
# if it isn't already there. Override the install dir with PREFIX=/usr/local.
set -euo pipefail

REPO="NexRushVr/optimized-discord-gifs-avif"
BRANCH="${AVIFTOOLS_BRANCH:-main}"
BASE="https://raw.githubusercontent.com/$REPO/$BRANCH/bin"
PREFIX="${PREFIX:-$HOME/.local/bin}"

echo "Installing avifconvert + remove-avif-bg -> $PREFIX"
mkdir -p "$PREFIX"

fetch() {
  local name="$1"
  echo "  - $name"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL "$BASE/$name" -o "$PREFIX/$name"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "$PREFIX/$name" "$BASE/$name"
  else
    echo "Need curl or wget to download." >&2; exit 1
  fi
  chmod +x "$PREFIX/$name"
}

fetch avifconvert
fetch remove-avif-bg

echo ""
echo "Done."

# PATH hint.
case ":$PATH:" in
  *":$PREFIX:"*) echo "'$PREFIX' is already on your PATH." ;;
  *)
    echo "Add '$PREFIX' to your PATH, e.g. add this to ~/.zshrc or ~/.bashrc:"
    echo "    export PATH=\"$PREFIX:\$PATH\""
    ;;
esac

echo ""
echo "Requirements (install with Homebrew on macOS):"
echo "    brew install ffmpeg imagemagick      # ffmpeg must include libsvtav1"
echo "    pip install \"rembg[cpu,cli]\"          # optional, for AI background removal"
echo ""
echo "Try:  avifconvert --crf 30 --fps 30 --max-width 480"
