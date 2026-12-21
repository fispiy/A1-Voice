#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
CONFIGURATION="${1:-debug}"
SOURCE="$ROOT_DIR/Resources/mlx.metallib"
PROVENANCE="$ROOT_DIR/Resources/mlx.metallib.provenance.json"
BUILD_DIR="$ROOT_DIR/.build/$CONFIGURATION"

if [[ ! -f "$SOURCE" ]]; then
  "$ROOT_DIR/scripts/build-metal.sh"
fi
if [[ ! -f "$PROVENANCE" ]]; then
  echo "Missing Metal provenance: $PROVENANCE" >&2
  exit 1
fi
actual_hash="$(shasum -a 256 "$SOURCE" | awk '{print $1}')"
if ! grep -Fq "\"artifact_sha256\": \"$actual_hash\"" "$PROVENANCE"; then
  echo "Metal provenance does not match the source artifact." >&2
  exit 1
fi
if [[ ! -d "$BUILD_DIR" ]]; then
  echo "Build directory does not exist: $BUILD_DIR" >&2
  exit 1
fi

cp "$SOURCE" "$BUILD_DIR/mlx.metallib"
cmp -s "$SOURCE" "$BUILD_DIR/mlx.metallib" || {
  echo "Staged release Metal library does not match the verified source artifact." >&2
  exit 1
}

test_hosts=("$BUILD_DIR"/*.xctest/Contents/MacOS(N))
for host in "${test_hosts[@]}"; do
  cp "$SOURCE" "$host/mlx.metallib"
  cmp -s "$SOURCE" "$host/mlx.metallib" || {
    echo "Staged test Metal library does not match the verified source artifact: $host" >&2
    exit 1
  }
done

shasum -a 256 "$SOURCE" "$BUILD_DIR/mlx.metallib"
for host in "${test_hosts[@]}"; do
  shasum -a 256 "$host/mlx.metallib"
done
