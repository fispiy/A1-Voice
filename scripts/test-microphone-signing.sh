#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
app="$temp/A1 Voice.app"
mkdir -p "$app/Contents/MacOS"
cp Resources/Info.plist "$app/Contents/"
cp .build/release/A1Voice "$app/Contents/MacOS/"
codesign --force --sign - --options runtime "$app"
if scripts/check-microphone.sh "$app" >/dev/null 2>&1; then
  echo "Unexpectedly accepted a hardened build with no audio-input entitlement"
  exit 1
fi
codesign --force --sign - --options runtime --entitlements Resources/A1Voice.entitlements "$app"
scripts/check-microphone.sh "$app"
