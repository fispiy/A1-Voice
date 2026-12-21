#!/bin/zsh
set -euo pipefail

destination="${1:?Pass the full destination path for the Applications alias}"
parent="${destination:h}"
name="${destination:t}"

[[ "$(uname -s)" == Darwin ]] || { echo "Applications aliases require macOS"; exit 1; }
[[ ! -e "$destination" ]] || { echo "Refusing to replace $destination"; exit 1; }
mkdir -p "$parent"

# A Finder alias renders as the familiar Applications folder and remains a real drag target.
# A plain POSIX symlink can appear as an empty generic icon in recent Finder versions.
osascript \
  -e 'on run argv' \
  -e 'set destinationFolder to POSIX file (item 1 of argv)' \
  -e 'set aliasName to item 2 of argv' \
  -e 'tell application "Finder" to make new alias file at destinationFolder to POSIX file "/Applications" with properties {name:aliasName}' \
  -e 'end run' \
  "$parent" "$name" >/dev/null

[[ -f "$destination" ]]
file "$destination" | grep -q 'MacOS Alias file'

# Finder on recent macOS versions can omit the system icon for aliases inside an APFS
# disk image. Embed the canonical Applications folder icon so the drop target is obvious.
icon_source="/System/Library/CoreServices/CoreTypes.bundle/Contents/Resources/ApplicationsFolderIcon.icns"
icon_work="$(mktemp -d /tmp/a1-applications-icon.XXXXXX)"
cp "$icon_source" "$icon_work/ApplicationsFolderIcon.icns"
sips -i "$icon_work/ApplicationsFolderIcon.icns" >/dev/null
xcrun DeRez -only icns "$icon_work/ApplicationsFolderIcon.icns" > "$icon_work/icon.rsrc"
xcrun Rez -append "$icon_work/icon.rsrc" -o "$destination"
xcrun SetFile -a C "$destination"
rm -rf -- "$icon_work"

xattr -p com.apple.ResourceFork "$destination" >/dev/null
