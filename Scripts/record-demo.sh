#!/bin/bash
# Renders Assets/demo.gif from the real panel and island views (Tests/DemoTests.swift).
# Frames come from off-screen layer rendering; the display is never captured.
# Usage: Scripts/record-demo.sh [frames-dir]   (frames are deleted unless a directory is given)
set -euo pipefail
cd "$(dirname "$0")/.."
ffmpeg=${FFMPEG:-$(command -v ffmpeg || echo /opt/homebrew/bin/ffmpeg)}
if [[ -n "${1:-}" ]]; then
  frames="$1"
  rm -rf "$frames"
else
  frames=$(mktemp -d)
  trap 'rm -rf "$frames"' EXIT
fi
run=(swift test -j 2 --filter recordDemo)
if [[ -x "$HOME/.local/bin/ze-heavy-guard" ]]; then run=("$HOME/.local/bin/ze-heavy-guard" -- "${run[@]}"); fi
ATOLL_DEMO_DIR="$frames" "${run[@]}"
"$ffmpeg" -loglevel error -y -framerate 24 -i "$frames/frame_%04d.png" \
  -vf "scale=960:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=256:stats_mode=diff[p];[b][p]paletteuse=dither=sierra2_4a:diff_mode=rectangle" \
  -loop 0 Assets/demo.gif
ls -lh Assets/demo.gif
