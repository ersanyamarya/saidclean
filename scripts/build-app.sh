#!/usr/bin/env bash
# Builds, assembles and signs build/Saidclean.app.
#   scripts/build-app.sh [--install]
# SIGN_TIMESTAMP=1 adds the secure timestamp that notarization needs.
# SIGN_IDENTITY picks the signing identity (name or SHA-1) when the keychain has more than one.
set -euo pipefail
cd "$(dirname "$0")/.."

install=false
case "${1:-}" in
  "") ;;
  --install) install=true ;;
  *) echo "usage: scripts/build-app.sh [--install]" >&2; exit 2 ;;
esac

# Never ad-hoc: its signature changes on every build, and macOS would drop the permission grants.
identity=${SIGN_IDENTITY:-}
if [ -z "$identity" ]; then
  hashes=$(security find-identity -v -p codesigning | awk '/"Apple Development:/ {print $2}' | sort -u)
  count=$(printf '%s' "$hashes" | grep -c . || true)
  if [ "$count" -ne 1 ]; then
    echo "Found $count 'Apple Development' signing identities. Set SIGN_IDENTITY to the one to use" >&2
    echo "(list them with: security find-identity -v -p codesigning)." >&2
    exit 1
  fi
  identity=$hashes
fi
if [ "$identity" = "-" ]; then
  echo "Ad-hoc signing is not supported: it resets permissions on every build." >&2
  exit 1
fi

swift build -c release --product Saidclean
bin=$(swift build -c release --show-bin-path)

app=build/Saidclean.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/Saidclean" "$app/Contents/MacOS/Saidclean"
cp Support/Info.plist "$app/Contents/Info.plist"
cp Support/Saidclean.icns Support/MenuBarIcon.png Support/MenuBarIcon@2x.png "$app/Contents/Resources/"

timestamp=--timestamp=none
[ -n "${SIGN_TIMESTAMP:-}" ] && timestamp=--timestamp
codesign --force --options runtime "$timestamp" \
  --entitlements Support/Saidclean.entitlements --sign "$identity" "$app"
codesign --verify --strict "$app"
echo "built and signed $app"

if $install; then
  dest="$HOME/Applications/Saidclean.app"
  pkill -x Saidclean || true
  for _ in $(seq 50); do pgrep -x Saidclean >/dev/null || break; sleep 0.1; done
  mkdir -p "$HOME/Applications"
  rm -rf "$dest"
  ditto "$app" "$dest"
  echo "installed to $dest"
fi
