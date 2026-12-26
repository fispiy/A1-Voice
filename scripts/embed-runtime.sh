#!/bin/zsh
set -euo pipefail
app="${1:?Provide an unsigned staging bundle}"
exe="$app/Contents/MacOS/A1Voice"
frameworks="$app/Contents/Frameworks"
mkdir -p "$frameworks"
libs="$(xcrun swift-stdlib-tool --print --platform macosx --scan-executable "$exe")"
if [[ -n "$libs" ]]; then
  xcrun swift-stdlib-tool --copy --platform macosx --scan-executable "$exe" --destination "$frameworks"
  for lib in "${(@f)libs}"; do
    [[ -f "$frameworks/${lib:t}" ]] || { echo "Missing Swift runtime: ${lib:t}" >&2; exit 1; }
  done
fi
rpaths="$(otool -l "$exe" | awk '/cmd LC_RPATH/{getline; getline; sub(/^[[:space:]]*path /,""); sub(/ [(]offset .*/,"");print}')"
for dir in "${(@f)rpaths}"; do
  case "$dir" in
    /usr/lib/swift|@loader_path|@executable_path/../Frameworks) ;;
    /*/Toolchains/*/usr/lib/swift*/macosx) install_name_tool -delete_rpath "$dir" "$exe" ;;
    *) echo "Unexpected runtime search path: $dir" >&2; exit 1 ;;
  esac
done
if [[ -n "$libs" && "$rpaths" != *'@executable_path/../Frameworks'* ]]; then
  install_name_tool -add_rpath '@executable_path/../Frameworks' "$exe"
fi
