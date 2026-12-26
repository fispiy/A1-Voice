#!/bin/zsh
set -euo pipefail
app="${1:?Provide a signed app}"
info="$app/Contents/Info.plist"
[[ -n "$(/usr/libexec/PlistBuddy -c 'Print :NSMicrophoneUsageDescription' "$info")" ]] || exit 1
entitlements="$(mktemp)"
trap 'rm -f "$entitlements"' EXIT
codesign -d --entitlements - --xml "$app" >"$entitlements"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.security.device.audio-input' "$entitlements")" == true ]] || {
  echo "Missing audio-input entitlement on signed app" >&2
  exit 1
}
