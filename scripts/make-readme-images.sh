#!/usr/bin/env bash
# Rebuilds docs/images/*.png: real app views with sample data, then the pages in docs/images/src.
# Needs Google Chrome and a Retina display. App windows show briefly on screen.
set -euo pipefail
cd "$(dirname "$0")/.."

chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[ -x "$chrome" ] || { echo "Google Chrome is needed to render the images." >&2; exit 1; }
out=$PWD/docs/images

SCREENSHOTS_DIR=$out swift test --filter ReadmeScreenshots

page() {  # name width height
  local theme
  for theme in light dark; do
    "$chrome" --headless=new --hide-scrollbars --force-device-scale-factor=2 --allow-file-access-from-files \
      --window-size="$2,$3" --screenshot="$out/$1-$theme.png" "file://$out/src/$1.html#$theme" 2>/dev/null
  done
}
page hero 1600 800
page overlay 1600 320
page flow 1120 552
