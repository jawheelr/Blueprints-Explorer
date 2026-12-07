#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

[[ "$(id -u)" -ne 0 ]] || { echo "ERROR: Do not run this build with sudo." >&2; exit 1; }

VERSION="${APP_VERSION:-1.0.0}"
ARCH="${BUILD_ARCH:-$(uname -m)}"
APP_IDENTITY="${BE_APP_SIGN_IDENTITY:-}"
INSTALLER_IDENTITY="${BE_INSTALLER_SIGN_IDENTITY:-}"
NOTARY_PROFILE="${BE_NOTARY_PROFILE:-}"
NOTARIZE=1

usage() {
  cat <<EOF
Usage: ./build.sh [options]
  --version <version>          Release version (default: $VERSION)
  --arch <arm64|x86_64>        Build architecture (default: $ARCH)
  --sign-app <identity>        Developer ID Application identity or fingerprint
  --sign-installer <identity>  Developer ID Installer identity
  --notary-profile <name>      notarytool Keychain profile
  --skip-notarization          Produce test artifacts without notarization
  --help                       Show this help
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --version) VERSION="$2"; shift 2 ;;
    --arch) ARCH="$2"; shift 2 ;;
    --sign-app) APP_IDENTITY="$2"; shift 2 ;;
    --sign-installer) INSTALLER_IDENTITY="$2"; shift 2 ;;
    --notary-profile) NOTARY_PROFILE="$2"; shift 2 ;;
    --skip-notarization) NOTARIZE=0; shift ;;
    --help|-h) usage; exit 0 ;;
    *) echo "ERROR: Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

[[ "$ARCH" == "arm64" || "$ARCH" == "x86_64" ]] || { echo "ERROR: Unsupported architecture: $ARCH" >&2; exit 2; }
for tool in swift codesign pkgbuild hdiutil ditto plutil; do command -v "$tool" >/dev/null || { echo "ERROR: Required tool not found: $tool" >&2; exit 1; }; done
[[ -f Package.swift ]] || { echo "ERROR: Package.swift is missing." >&2; exit 1; }
[[ -f Info.plist ]] || { echo "ERROR: Info.plist is missing." >&2; exit 1; }
[[ -f Resources/AppleSchema/apple-device-management-catalog.json ]] || { echo "ERROR: Apple schema catalog is missing." >&2; exit 1; }
[[ -f Resources/JamfComponents/jamf-blueprint-components.json ]] || { echo "ERROR: Jamf component catalog is missing." >&2; exit 1; }
[[ -f Resources/AppleSchema/apple-device-management-index.json ]] || { echo "ERROR: Apple schema index is missing." >&2; exit 1; }
APP_NAME="Blueprints Explorer"
FINAL_APP="dist/$APP_NAME.app"
PKG="dist/Blueprints-Explorer-$VERSION.pkg"
DMG="dist/Blueprints-Explorer-$VERSION.dmg"
STANDALONE_ZIP="dist/Blueprints-Explorer-$VERSION-Standalone-App.zip"
BUILD_DIR=".build/release-$ARCH"
ARTIFACTS=".build-artifacts"
STAGE_APP="$ARTIFACTS/stage/$APP_NAME.app"
PKGROOT="$ARTIFACTS/pkgroot"
DMGROOT="$ARTIFACTS/dmg"
LOG="$ARTIFACTS/build-$VERSION.log"

rm -rf "$BUILD_DIR" "$ARTIFACTS" dist
mkdir -p "$ARTIFACTS" "$STAGE_APP/Contents/MacOS" "$STAGE_APP/Contents/Resources/AppleSchema" "$STAGE_APP/Contents/Resources/JamfComponents" dist
exec > >(tee "$LOG") 2>&1

fail() {
  local code=$?
  echo
  echo "BUILD FAILED (exit $code). No partial application was published to dist/."
  echo "Build log: $LOG"
  exit "$code"
}
trap fail ERR

echo "Building Blueprints Explorer $VERSION for $ARCH"
echo "Swift: $(swift --version | head -1)"

echo "==> Building Swift products"
swift build -c release --arch "$ARCH" --build-path "$BUILD_DIR"
SWIFT_BIN="$(swift build -c release --arch "$ARCH" --build-path "$BUILD_DIR" --show-bin-path)"
[[ -x "$SWIFT_BIN/BlueprintsExplorer" ]] || { echo "ERROR: BlueprintsExplorer was not produced at $SWIFT_BIN/BlueprintsExplorer" >&2; find "$BUILD_DIR" -type f -name BlueprintsExplorer -print >&2 || true; false; }

case "$(file -b "$SWIFT_BIN/BlueprintsExplorer")" in
  *"$ARCH"*) ;;
  *) echo "ERROR: BlueprintsExplorer does not contain the requested architecture $ARCH: $(file -b "$SWIFT_BIN/BlueprintsExplorer")" >&2; false ;;
esac

echo "==> Assembling staged application bundle"
cp "$SWIFT_BIN/BlueprintsExplorer" "$STAGE_APP/Contents/MacOS/BlueprintsExplorer"
cp Info.plist "$STAGE_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$STAGE_APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$STAGE_APP/Contents/Info.plist"
plutil -lint "$STAGE_APP/Contents/Info.plist"
cp Resources/AppMark.png "$STAGE_APP/Contents/Resources/AppMark.png"
cp Resources/AppleSchema/*.json "$STAGE_APP/Contents/Resources/AppleSchema/"
cp Resources/JamfComponents/*.json "$STAGE_APP/Contents/Resources/JamfComponents/"
if command -v iconutil >/dev/null && [[ -d Resources/AppIcon.iconset ]]; then
  iconutil -c icns Resources/AppIcon.iconset -o "$STAGE_APP/Contents/Resources/AppIcon.icns"
fi
chmod 755 "$STAGE_APP/Contents/MacOS/BlueprintsExplorer"

[[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$STAGE_APP/Contents/Info.plist")" == "BlueprintsExplorer" ]] || { echo "ERROR: CFBundleExecutable does not match BlueprintsExplorer." >&2; false; }
[[ -x "$STAGE_APP/Contents/MacOS/BlueprintsExplorer" ]] || { echo "ERROR: Main app executable is absent from the staged bundle." >&2; false; }
[[ -f "$STAGE_APP/Contents/Resources/AppleSchema/apple-device-management-catalog.json" ]] || { echo "ERROR: Schema catalog is absent from the staged bundle." >&2; false; }

echo "==> Signing application bundle"
if [[ -n "$APP_IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" "$STAGE_APP/Contents/MacOS/BlueprintsExplorer"
  codesign --force --options runtime --timestamp --sign "$APP_IDENTITY" "$STAGE_APP"
else
  codesign --force --sign - "$STAGE_APP/Contents/MacOS/BlueprintsExplorer"
  codesign --force --sign - "$STAGE_APP"
fi
codesign --verify --deep --strict --verbose=4 "$STAGE_APP"

# Publish only after the complete staged app has passed bundle and signature validation.
ditto "$STAGE_APP" "$FINAL_APP"
[[ -x "$FINAL_APP/Contents/MacOS/BlueprintsExplorer" ]] || { echo "ERROR: Published standalone app is incomplete." >&2; false; }

echo "==> Creating standalone app ZIP"
ditto -c -k --sequesterRsrc --keepParent "$FINAL_APP" "$STANDALONE_ZIP"

echo "==> Creating installer PKG"
mkdir -p "$PKGROOT/Applications"
ditto "$FINAL_APP" "$PKGROOT/Applications/$APP_NAME.app"
PKGBUILD_ARGS=(--root "$PKGROOT" --install-location / --identifier com.jawheelr.blueprintsexplorer --version "$VERSION")
if [[ -n "$INSTALLER_IDENTITY" ]]; then PKGBUILD_ARGS+=(--sign "$INSTALLER_IDENTITY"); fi
pkgbuild "${PKGBUILD_ARGS[@]}" "$PKG"
[[ -f "$PKG" ]] || { echo "ERROR: PKG was not produced." >&2; false; }
if [[ -n "$INSTALLER_IDENTITY" ]]; then pkgutil --check-signature "$PKG"; fi

if [[ "$NOTARIZE" -eq 1 && -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$PKG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$PKG"
  xcrun stapler validate "$PKG"
fi

echo "==> Creating DMG"
mkdir -p "$DMGROOT"
ditto "$FINAL_APP" "$DMGROOT/$APP_NAME.app"
cp "$PKG" "$DMGROOT/"
hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$DMGROOT" -ov -format UDZO "$DMG"
[[ -f "$DMG" ]] || { echo "ERROR: DMG was not produced." >&2; false; }

if [[ "$NOTARIZE" -eq 1 && -n "$NOTARY_PROFILE" ]]; then
  xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG"
  xcrun stapler validate "$DMG"
fi

if [[ -n "$APP_IDENTITY" ]]; then spctl --assess --type execute --verbose=4 "$FINAL_APP"; fi
if [[ -n "$INSTALLER_IDENTITY" ]]; then spctl --assess --type install --verbose=4 "$PKG"; fi

trap - ERR
printf '\nBUILD COMPLETE\n  Standalone app: %s\n  Standalone ZIP: %s\n  Installer PKG:  %s\n  Disk image DMG: %s\n  Build log:      %s\n' "$FINAL_APP" "$STANDALONE_ZIP" "$PKG" "$DMG" "$LOG"
ls -lh "$FINAL_APP/Contents/MacOS/BlueprintsExplorer" "$STANDALONE_ZIP" "$PKG" "$DMG"
