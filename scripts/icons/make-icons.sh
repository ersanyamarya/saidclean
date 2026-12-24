#!/usr/bin/env bash
# Regenerates the app icon and menu bar icon in Support/ from docs/brand. Run after changing the mark or colors.
set -euo pipefail
cd "$(dirname "$0")/../.."

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

color() { plutil -extract "color.light.$1" raw -o - docs/brand/tokens.json; }
shapes=$(sed -e 's/^<svg[^>]*>//' -e 's/<\/svg>.*$//' docs/brand/mark.svg)

# App icon: 824 pt rounded tile on a 1024 pt canvas (the macOS icon grid), mark at 544 pt.
tinted=${shapes//#000000/$(color foreground)}
tinted=${tinted//#FF0000/$(color primary)}
cat >"$work/app.svg" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<rect x="100" y="100" width="824" height="824" rx="185" fill="$(color background)"/>
<g transform="translate(234.3,240) scale(5.667)">$tinted</g>
</svg>
SVG
sips -s format png "$work/app.svg" --out "$work/app.png" >/dev/null

iconset="$work/Saidclean.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
  sips -z $size $size "$work/app.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$work/app.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o Support/Saidclean.icns

# Menu bar: black template image, macOS tints it. The viewBox crops to the mark so it fills 18 pt.
mono=${shapes//#FF0000/#000000}
for scale in 1 2; do
  px=$((18 * scale))
  suffix=""
  [ $scale = 2 ] && suffix="@2x"
  cat >"$work/menu.svg" <<SVG
<svg xmlns="http://www.w3.org/2000/svg" width="$px" height="$px" viewBox="2 2 92 92">$mono</svg>
SVG
  sips -s format png "$work/menu.svg" --out "Support/MenuBarIcon$suffix.png" >/dev/null
done

echo "wrote Support/Saidclean.icns Support/MenuBarIcon.png Support/MenuBarIcon@2x.png"
