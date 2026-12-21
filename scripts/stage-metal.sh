#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
CONFIGURATION="${1:-debug}"
SOURCE="$ROOT_DIR/Resources/mlx.metallib"
BUILD_DIR="$ROOT_DIR/.build/$CONFIGURATION"

if [[ ! -f "$SOURCE" ]]; then
  "$ROOT_DIR/scripts/build-metal.sh"
fi
if [[ ! -d "$BUILD_DIR" ]]; then
  echo "Build directory does not exist: $BUILD_DIR" >&2
  exit 1
fi

cp "$SOURCE" "$BUILD_DIR/mlx.metallib"

test_hosts=("$BUILD_DIR"/*.xctest/Contents/MacOS(N))
for host in "${test_hosts[@]}"; do
  cp "$SOURCE" "$host/mlx.metallib"
done

shasum -a 256 "$SOURCE" "$BUILD_DIR/mlx.metallib"
for host in "${test_hosts[@]}"; do
  shasum -a 256 "$host/mlx.metallib"
done
