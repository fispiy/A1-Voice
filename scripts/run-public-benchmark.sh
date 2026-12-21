#!/bin/zsh
set -euo pipefail

ROOT_DIR="${0:A:h:h}"
ENV_DIR="$ROOT_DIR/work/benchmark-env"
DATA_DIR="$ROOT_DIR/work/voice-arena-public"
RUN_ID="$(date -u +%Y%m%dT%H%M%SZ)"
RESULT_DIR="$ROOT_DIR/work/benchmarks/$RUN_ID"

cd "$ROOT_DIR"
python3 -m venv "$ENV_DIR"
"$ENV_DIR/bin/pip" install --quiet -r benchmarks/requirements.txt
"$ENV_DIR/bin/python" scripts/prepare-voice-arena.py

swift build --product a1-eval --disable-sandbox
swift build --product a1-bench --disable-sandbox
cp Resources/mlx.metallib .build/debug/mlx.metallib
mkdir -p "$RESULT_DIR"
swift run --skip-build a1-eval \
  "$DATA_DIR/manifest.jsonl" \
  "$RESULT_DIR/predictions.jsonl" \
  --profile general --language en

for stage in raw basic vedu; do
  swift run --skip-build a1-bench \
    "$RESULT_DIR/predictions.jsonl" --stage "$stage" \
    --manifest "$DATA_DIR/manifest.jsonl" > "$RESULT_DIR/$stage-metrics.json"
done

benchmarks/scripts/analyze-pipeline.py \
  "$RESULT_DIR/predictions.jsonl" \
  "$RESULT_DIR/pipeline-summary.json" \
  "$RESULT_DIR/case-deltas.csv"

echo "Immutable run: $RESULT_DIR"
echo "Score them with the official amend-va package before publishing a parity claim."
