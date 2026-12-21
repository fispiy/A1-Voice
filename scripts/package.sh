#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
OUTPUT_DIR="$ROOT_DIR/outputs"
APP_DIR="$OUTPUT_DIR/A1 Voice.app"
DMG_PATH="$OUTPUT_DIR/A1-Voice.dmg"
DIST_DIR="$OUTPUT_DIR/A1 Voice Distribution"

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

codesign --force --deep --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

mkdir -p "$DIST_DIR/Documentation"
ditto "$APP_DIR" "$DIST_DIR/A1 Voice.app"
ln -s /Applications "$DIST_DIR/Applications"
cp "README.md" "$DIST_DIR/Documentation/README.md"
cp "SOURCE.md" "$DIST_DIR/Documentation/SOURCE.md"
cp "LICENSE" "$DIST_DIR/Documentation/LICENSE"
cp "PRIVACY.md" "$DIST_DIR/Documentation/PRIVACY.md"
cp "THIRD_PARTY_NOTICES.md" "$DIST_DIR/Documentation/THIRD_PARTY_NOTICES.md"
cp "Resources/mlx.metallib.provenance.json" "$DIST_DIR/Documentation/mlx.metallib.provenance.json"
hdiutil create -volname "A1 Voice" -srcfolder "$DIST_DIR" -ov -format UDZO "$DMG_PATH"

echo "$APP_DIR"
echo "$DMG_PATH"
