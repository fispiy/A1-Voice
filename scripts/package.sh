#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
OUTPUT_DIR="$ROOT_DIR/outputs"
APP_DIR="$OUTPUT_DIR/A1 Voice.app"
DMG_PATH="$OUTPUT_DIR/A1-Voice.dmg"
DIST_DIR="$OUTPUT_DIR/A1 Voice Distribution"
SIGN_IDENTITY="${A1_SIGN_IDENTITY:--}"

cd "$ROOT_DIR"
CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.build/swiftpm-cache" \
swift build -c release --disable-sandbox

if [[ ! -f "$ROOT_DIR/Resources/mlx.metallib" ]]; then
  "$ROOT_DIR/scripts/build-metal.sh"
fi
"$ROOT_DIR/scripts/stage-metal.sh" release

/bin/rm -rf "$APP_DIR" "$DIST_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"
cp ".build/release/A1Voice" "$APP_DIR/Contents/MacOS/A1Voice"
cp "Resources/mlx.metallib" "$APP_DIR/Contents/MacOS/mlx.metallib"
cp "Resources/Info.plist" "$APP_DIR/Contents/Info.plist"
SOURCE_REVISION="$(git rev-parse --short=12 HEAD)"
BUILD_NUMBER="$(git rev-list --count HEAD)"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :A1SourceRevision $SOURCE_REVISION" "$APP_DIR/Contents/Info.plist"
cp "Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "README.md" "$OUTPUT_DIR/README.md"
cp "RESEARCH.md" "$OUTPUT_DIR/A1-Research.md"
cp "LICENSE" "$OUTPUT_DIR/LICENSE"
cp "PRIVACY.md" "$OUTPUT_DIR/PRIVACY.md"
cp "THIRD_PARTY_NOTICES.md" "$OUTPUT_DIR/THIRD_PARTY_NOTICES.md"
cp "Resources/A1-logo.svg" "$OUTPUT_DIR/A1-logo.svg"
cp "Resources/mlx.metallib.provenance.json" "$OUTPUT_DIR/mlx.metallib.provenance.json"
cp "SOURCE.md" "$OUTPUT_DIR/SOURCE.md"

"$ROOT_DIR/scripts/embed-runtime.sh" "$APP_DIR"
sign_args=(--force --sign "$SIGN_IDENTITY")
if [[ -n "${A1_NOTARY_PROFILE:-}" ]]; then
  [[ "$SIGN_IDENTITY" == "Developer ID Application:"* ]] || { echo "Developer ID Application required"; exit 1; }
  sign_args+=(--timestamp --options runtime)
fi
codesign "${sign_args[@]}" "$APP_DIR/Contents/MacOS/mlx.metallib"
for library in "$APP_DIR"/Contents/Frameworks/*.dylib(N); do
  codesign "${sign_args[@]}" "$library"
done
codesign "${sign_args[@]}" --entitlements "$ROOT_DIR/Resources/A1Voice.entitlements" "$APP_DIR"
"$ROOT_DIR/scripts/check-microphone.sh" "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

if [[ -n "${A1_NOTARY_PROFILE:-}" ]]; then
  archive="$(mktemp -d)/A1.zip"
  ditto -c -k --keepParent "$APP_DIR" "$archive"
  xcrun notarytool submit "$archive" --keychain-profile "$A1_NOTARY_PROFILE" --wait
  xcrun stapler staple "$APP_DIR"
  rm "$archive"
  rmdir "${archive:h}"
fi
mkdir -p "$DIST_DIR"
ditto "$APP_DIR" "$DIST_DIR/A1 Voice.app"
"$ROOT_DIR/scripts/create-applications-alias.sh" "$DIST_DIR/Applications"
command -v create-dmg >/dev/null || {
  echo "Install the free MIT-licensed packaging tool with: brew install create-dmg"
  exit 1
}
create-dmg \
  --volname "A1 Voice" \
  --volicon "$ROOT_DIR/Resources/AppIcon.icns" \
  --background "$ROOT_DIR/Resources/DMGBackground.png" \
  --window-pos 180 120 \
  --window-size 660 400 \
  --text-size 13 \
  --icon-size 112 \
  --icon "A1 Voice.app" 180 215 \
  --icon "Applications" 480 215 \
  --hide-extension "A1 Voice.app" \
  --sandbox-safe --filesystem HFS+ \
  --no-internet-enable \
  --overwrite \
  "$DMG_PATH" "$DIST_DIR"

if [[ -n "${A1_NOTARY_PROFILE:-}" ]]; then
  codesign "${sign_args[@]}" "$DMG_PATH"
  xcrun notarytool submit "$DMG_PATH" --keychain-profile "$A1_NOTARY_PROFILE" --wait
  xcrun stapler staple "$DMG_PATH"
  "$ROOT_DIR/scripts/check-release.sh" "$DMG_PATH"
fi
echo "$APP_DIR"
echo "$DMG_PATH"
