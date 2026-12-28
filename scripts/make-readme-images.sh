#!/usr/bin/env bash
# Rebuilds docs/images/*.png: real app views with sample data, then the pages in docs/images/src.
# Needs Google Chrome, a Retina display and stack-capture from @gentlemans-stack/capture. Until that is on npm,
# point STACK_CAPTURE at a checkout: STACK_CAPTURE="node ../gentlemans-stack/tools/capture/src/cli.ts"
# App windows show briefly on screen.
set -euo pipefail
cd "$(dirname "$0")/.."

chrome="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
[ -x "$chrome" ] || { echo "Google Chrome is needed to render the images." >&2; exit 1; }
out=$PWD/docs/images

# The views, drawn with the made-up data in Tests/DictationCoreTests/CaptureDemo.swift. See capture.yaml.
${STACK_CAPTURE:-stack-capture} run
shots=dist/saidclean/captures/window
for page in words workflows history menu; do
  cp "$shots/$page.png" "$out/$page-light.png"
  cp "$shots/dark/$page.png" "$out/$page-dark.png"
done
for state in listening processing pasted; do
  cp "$shots/dark/overlay-$state.png" "$out/overlay-$state.png"
done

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
