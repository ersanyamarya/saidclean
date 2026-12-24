# Building

Run these from the project root:

```sh
scripts/build-app.sh            # builds, assembles and signs build/Saidclean.app
scripts/build-app.sh --install  # also quits the running app and copies it to ~/Applications/Saidclean.app
swift test                      # runs the tests
```

You need Xcode with the Swift 6.2 toolchain (`Package.swift` uses `swift-tools-version: 6.2`).

## Signing identity

The build script signs every build with one "Apple Development" identity. The bundle ID stays `com.sanyamarya.saidclean`.
Signing with the same identity every time keeps your permission grants.

- If the keychain has exactly one "Apple Development" identity, the script uses it.
- If it has more than one, or none, the script stops. Pick one and set it:

  ```sh
  security find-identity -v -p codesigning
  SIGN_IDENTITY="<name or SHA-1 hash>" scripts/build-app.sh --install
  ```

- `SIGN_IDENTITY=-` (ad-hoc) is refused.

## Icons and README images

- `scripts/icons/make-icons.sh` rebuilds the app icon and menu bar icon in `Support/`. Run it after changing the mark or
  colors in `docs/brand/`. It uses `sips`, `iconutil` and `plutil`.
- `scripts/make-readme-images.sh` rebuilds `docs/images/`. It captures the app's real views with sample data, then renders
  the pages in `docs/images/src/`. It needs Google Chrome and a Retina display, and app windows show briefly on screen.
