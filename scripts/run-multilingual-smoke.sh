#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)"
RUN_DIR="$ROOT_DIR/work/multilingual-smoke-$RUN_ID"

cd "$ROOT_DIR"
swift build --product a1-eval --disable-sandbox
benchmarks/scripts/prepare-multilingual-smoke.py --output "$RUN_DIR"
.build/debug/a1-eval "$RUN_DIR/manual-manifest.jsonl" "$RUN_DIR/manual-predictions.jsonl" --no-vedu --language auto
.build/debug/a1-eval "$RUN_DIR/auto-manifest.jsonl" "$RUN_DIR/auto-predictions.jsonl" --no-vedu --language auto
benchmarks/scripts/analyze-multilingual-smoke.py \
  "$RUN_DIR/manual-predictions.jsonl" "$RUN_DIR/auto-predictions.jsonl" "$RUN_DIR/summary.json"
echo "Synthetic multilingual smoke run: $RUN_DIR"
