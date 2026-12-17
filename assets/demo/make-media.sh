#!/usr/bin/env bash
# Regenerate the screenshots and GIFs in assets/images.
# Needs: Xvfb, ImageMagick, GNU Emacs 28+, and posframe installed.
# The demo uses a canned backend, so no LanguageTool server is needed.
# Run from this directory:  bash make-media.sh
set -euo pipefail
cd "$(dirname "$0")"
Xvfb :99 -screen 0 1280x800x24 >/dev/null 2>&1 &
XPID=$!
trap 'kill $XPID' EXIT
sleep 2
cp notes.org notes.bak
for scene in walk idle menu ret keys; do
  rm -rf "frames-$scene"; mkdir "frames-$scene"
  cp notes.bak notes.org
  DEMO_OUT="$PWD/frames-$scene" DISPLAY=:99 emacs -Q -l demo.el -l "scene-$scene.el"
  args=()
  for f in frames-"$scene"/*.png; do
    ms=$(basename "$f" .png | sed 's/.*-//')
    args+=(-delay $((ms / 10)) "$f")
  done
  convert "${args[@]}" -crop 1244x582+0+0 +repage -resize 75% +dither \
    -colors 64 -layers OptimizeFrame -loop 0 "../images/demo-$scene.gif"
done
mv notes.bak notes.org
