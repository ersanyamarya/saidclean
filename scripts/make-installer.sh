#!/usr/bin/env bash
# Builds build/Saidclean-<version>.dmg, signed with a Developer ID and notarized by Apple.
#   scripts/make-installer.sh [--test]
# --test signs with the development identity and skips notarization. Do not publish that file.
# DEVELOPER_ID picks the identity when there is more than one. NOTARY_PROFILE names the notarytool
# keychain profile (default: saidclean).
set -euo pipefail
cd "$(dirname "$0")/.."

test=false
case "${1:-}" in
  "") ;;
  --test) test=true ;;
  *) echo "usage: scripts/make-installer.sh [--test]" >&2; exit 2 ;;
esac

profile=${NOTARY_PROFILE:-saidclean}
version=$(plutil -extract CFBundleShortVersionString raw Support/Info.plist)
app=build/Saidclean.app
dmg=build/Saidclean-$version.dmg
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

if $test; then
  dmg=build/Saidclean-$version-test.dmg
  scripts/build-app.sh
else
  identity=${DEVELOPER_ID:-}
  if [ -z "$identity" ]; then
    hashes=$(security find-identity -v -p codesigning | awk '/"Developer ID Application:/ {print $2}' | sort -u)
    count=$(printf '%s' "$hashes" | grep -c . || true)
    if [ "$count" -ne 1 ]; then
      echo "Found $count 'Developer ID Application' identities; exactly one is needed, or set DEVELOPER_ID." >&2
      echo "Create one in Xcode > Settings > Apple Accounts > Manage Certificates." >&2
      exit 1
    fi
    identity=$hashes
  fi
  # Fails early, before the build, when the credentials are missing.
  xcrun notarytool history --keychain-profile "$profile" >/dev/null || {
    echo "Save the notary credentials first: xcrun notarytool store-credentials $profile" >&2
    exit 1
  }
  SIGN_IDENTITY=$identity SIGN_TIMESTAMP=1 scripts/build-app.sh
fi

notarize() {  # file to submit, file to staple
  # notarytool can exit 0 for a rejected upload, so read the status.
  xcrun notarytool submit "$1" --keychain-profile "$profile" --wait --output-format json >"$work/result.json"
  if [ "$(plutil -extract status raw "$work/result.json")" != Accepted ]; then
    cat "$work/result.json" >&2
    echo "See why: xcrun notarytool log <id> --keychain-profile $profile" >&2
    exit 1
  fi
  xcrun stapler staple "$2"
}

# The app gets its own ticket, so it also opens offline after it is copied out of the disk image.
if ! $test; then
  ditto -c -k --keepParent "$app" "$work/Saidclean.zip"
  notarize "$work/Saidclean.zip" "$app"
fi

mkdir "$work/image"
ditto "$app" "$work/image/Saidclean.app"
ln -s /Applications "$work/image/Applications"
rm -f "$dmg"
hdiutil create -quiet -volname "Saidclean $version" -srcfolder "$work/image" -format UDZO "$dmg"

if ! $test; then
  codesign --sign "$identity" --timestamp "$dmg"
  notarize "$dmg" "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  spctl --assess --type execute --verbose "$app"
fi
echo "built $dmg"
shasum -a 256 "$dmg"
