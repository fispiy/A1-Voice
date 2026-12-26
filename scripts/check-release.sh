#!/bin/zsh
# Require Apple's distribution checks on the actual image before publishing.
set -euo pipefail
image="${1:?Provide the release DMG}"
hdiutil verify "$image"
xcrun stapler validate "$image"
spctl --assess --type open --context context:primary-signature -vv "$image"
mount="$(mktemp -d)"
hdiutil attach -readonly -nobrowse -mountpoint "$mount" "$image"
trap 'hdiutil detach "$mount"; rmdir "$mount"' EXIT
app="$mount/A1 Voice.app"
codesign --verify --strict --deep --verbose=2 "$app"
codesign --verify -R '=anchor apple generic and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and identifier "org.fispiy.a1voice"' "$app"
"${0:A:h}/check-microphone.sh" "$app"
xcrun stapler validate "$app"
syspolicy_check distribution "$app"
spctl --assess --type execute -vv "$app"
shasum -a 256 "$image"
