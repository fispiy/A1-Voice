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
