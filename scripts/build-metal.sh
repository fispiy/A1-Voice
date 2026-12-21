#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
MLX_ROOT="$ROOT_DIR/.build/checkouts/mlx-swift"
SOURCE_DIR="$MLX_ROOT/Source/Cmlx/mlx-generated/metal"
OUTPUT_PATH="$ROOT_DIR/Resources/mlx.metallib"
AIR_DIR="$(mktemp -d)"
trap 'rm -rf "$AIR_DIR"' EXIT

if [[ ! -d "$SOURCE_DIR" ]]; then
  echo "Resolve packages first: swift package resolve" >&2
  exit 1
fi

if ! xcrun --find metal >/dev/null 2>&1; then
  echo "Install Apple's free Metal toolchain: xcodebuild -downloadComponent MetalToolchain" >&2
  exit 1
fi

metal_files=("$SOURCE_DIR"/**/*.metal(N))
if (( ${#metal_files} == 0 )); then
  echo "No MLX Metal sources found" >&2
  exit 1
fi

for source in "${metal_files[@]}"; do
  relative="${source#$SOURCE_DIR/}"
  object_name="${relative//\//_}"
  xcrun -sdk macosx metal \
    -c -target air64-apple-macos14.0 \
    -fno-fast-math -Wno-c++17-extensions -Wno-c++20-extensions \
    "$source" -o "$AIR_DIR/${object_name%.metal}.air"
done

xcrun -sdk macosx metallib "$AIR_DIR"/*.air -o "$OUTPUT_PATH"
artifact_hash="$(shasum -a 256 "$OUTPUT_PATH" | awk '{print $1}')"
mlx_revision="$(git -C "$MLX_ROOT" rev-parse HEAD)"
metal_version="$(xcrun metal --version 2>&1 | head -1)"
printf '{\n  "artifact_sha256": "%s",\n  "mlx_swift_revision": "%s",\n  "target": "air64-apple-macos14.0",\n  "fast_math": false,\n  "compiler": "%s"\n}\n' \
  "$artifact_hash" "$mlx_revision" "$metal_version" > "$ROOT_DIR/Resources/mlx.metallib.provenance.json"
shasum -a 256 "$OUTPUT_PATH"
