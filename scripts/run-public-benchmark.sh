#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
ENV_DIR="$ROOT_DIR/work/benchmark-env"
DATA_DIR="$ROOT_DIR/work/voice-arena-public"
RESULT_DIR="$ROOT_DIR/benchmarks/runs"

cd "$ROOT_DIR"
python3 -m venv "$ENV_DIR"
"$ENV_DIR/bin/pip" install --quiet 'datasets>=4,<5'
"$ENV_DIR/bin/python" scripts/prepare-voice-arena.py

swift build --product a1-eval --disable-sandbox
cp Resources/mlx.metallib .build/debug/mlx.metallib
mkdir -p "$RESULT_DIR"
swift run --skip-build a1-eval \
  "$DATA_DIR/manifest.jsonl" \
  "$RESULT_DIR/a1-parakeet-v3-vedu.jsonl"

echo "Raw predictions: $RESULT_DIR/a1-parakeet-v3-vedu.jsonl"
echo "Score them with the official amend-va package before publishing a parity claim."
