#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
cd "$ROOT_DIR"

export CLANG_MODULE_CACHE_PATH="$ROOT_DIR/.build/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$ROOT_DIR/.build/swiftpm-cache"

if ! command -v rg >/dev/null 2>&1; then
  echo "Verification requires ripgrep (rg); refusing to skip the privacy scan." >&2
  exit 1
fi

if [[ ! -f "$ROOT_DIR/Resources/mlx.metallib" ]]; then
  "$ROOT_DIR/scripts/build-metal.sh"
fi

swift build --build-tests --disable-sandbox
"$ROOT_DIR/scripts/stage-metal.sh" debug
swift test --skip-build --disable-sandbox

swift build -c release --disable-sandbox
"$ROOT_DIR/scripts/test-microphone-signing.sh"
"$ROOT_DIR/scripts/stage-metal.sh" release

if rg -n --glob '*.swift' --glob '*.plist' \
  'URLSession|NWConnection|NSAllowsArbitraryLoads|api[_-]?key|TelemetryClient|AnalyticsClient' \
  Sources Resources; then
  echo "Review network/privacy-sensitive source matches above."
  exit 1
fi

echo "A1 verification passed."
