#!/bin/zsh
# Candidate for review on a Mac. A release operator must deliberately opt into submission.
set -euo pipefail
cd "${0:A:h:h}"
[[ "$(uname -s)" == Darwin ]] || { echo "Requires a Mac"; exit 1; }
[[ "$#" == 1 && "$1" == "--submit-to-apple" ]] || {
  echo "Read RELEASE.md and review the bundle first. This command would upload a signed DMG to Apple."
  exit 2
}
: "${A1_IDENTITY:?Set a Developer ID Application identity}"
: "${A1_NOTARY_PROFILE:?Set a notarytool Keychain profile name}"
[[ "$A1_IDENTITY" == 'Developer ID Application: '* ]] || { echo "Unexpected signing identity"; exit 2; }
[[ -z "$(git status --porcelain)" ]] || { echo "Start from a clean checkout"; exit 1; }
[[ ! -e "outputs/A1 Voice.app" && ! -e "outputs/A1 Voice Distribution" && ! -e "outputs/A1-Voice.dmg" ]] || {
  echo "Use a clean worktree with empty build outputs"
  exit 1
}
make verify
make package
[[ -z "$(git status --porcelain)" ]] || { echo "Build changed the checkout"; exit 1; }
work="$(mktemp -d "$PWD/outputs/distribution.XXXXXXXX")"
stage="$work/stage"
app="$stage/A1 Voice.app"
mkdir -p "$stage/Documentation"
ditto "outputs/A1 Voice.app" "$app"
revision="$(git rev-parse --short=12 HEAD)"
plist="$app/Contents/Info.plist"
[[ "$(/usr/libexec/PlistBuddy -c 'Print :A1SourceRevision' "$plist")" == "$revision" ]]
# Only the current single-executable bundle is supported. Audit and sign future dependencies inside-out.
for entry in "$app"/Contents/*(N); do
  case "${entry:t}" in
    MacOS|Resources|_CodeSignature|Info.plist) ;;
    *) echo "Unexpected bundle content: $entry"; exit 1 ;;
  esac
done
[[ -x "$app/Contents/MacOS/A1Voice" ]]
[[ -f "$app/Contents/MacOS/mlx.metallib" ]]
[[ -z "$(find "$app/Contents/MacOS" -type f ! -name A1Voice ! -name mlx.metallib -print -quit)" ]]
[[ -z "$(find "$app" -type l -print -quit)" ]]
[[ -z "$(find "$app/Contents/Resources" -type f ! -name AppIcon.icns ! -name mlx.metallib -print -quit)" ]]
cat > "$work/entitlements.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>
PLIST
codesign --force --timestamp --options runtime --entitlements "$work/entitlements.plist" --sign "$A1_IDENTITY" "$app"
codesign --verify --deep --strict --verbose=2 "$app"
ln -s /Applications "$stage/Applications"
cp LICENSE PRIVACY.md THIRD_PARTY_NOTICES.md SOURCE.md Resources/mlx.metallib.provenance.json "$stage/Documentation/"
git rev-parse HEAD > "$stage/Documentation/REVISION.txt"
dmg="$work/A1-Voice.dmg"
hdiutil create -volname "A1 Voice" -srcfolder "$stage" -format UDZO "$dmg"
codesign --timestamp --sign "$A1_IDENTITY" "$dmg"
codesign --verify --verbose=2 "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$A1_NOTARY_PROFILE" --wait --output-format json > "$work/status.json"
[[ "$(plutil -extract status raw -o - "$work/status.json")" == "Accepted" ]] || {
  echo "Inspect the submission result at $work/status.json"
  exit 1
}
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl -a -t open --context context:primary-signature -vv "$dmg"
(cd "$work" && shasum -a 256 A1-Voice.dmg > SHA256SUMS)
echo "Candidate only: $dmg"
echo "Test a quarantined download and the installed app before publishing."
