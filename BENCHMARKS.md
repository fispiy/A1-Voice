# Quality gates

The completed public diagnostic uses all 151 downloadable Voice Arena rows and publishes aggregate literal exact match, character error, WER, latency and non-text per-ID deltas. Corpus text and audio remain local. It is not labeled an official leaderboard reproduction because the current board scores 150 public and 607 private clips and the scored public ID manifest is not available in this checkout.

The sourced competitor snapshot and exact run protocol live in `benchmarks/`. As of 2026-12-20, Voice Arena's 757-clip leaderboard reports Wispr Flow Canto-2 at 83.487% ZER / 0.313% AMEND and Willow at 76.750% / 0.647%. These are targets, not A1 results.

The `1.0` gate is: Zero Edit Rate ≥ 82%; character edit rate ≤ 0.5%; self-correction accuracy ≥ 90%; vocabulary accuracy ≥ 97%; no answered transcript questions; stop-to-insert ≤ 1.2 seconds p95 on M1/16 GB; and insertion success ≥ 99.5% across native, browser, and Electron fixtures.

Until a paired, speaker-clustered holdout clears a predeclared noninferiority margin, releases are alpha/beta and must not claim Wispr or Willow parity.

## Commands

```sh
# Fast deterministic tests
swift test --disable-sandbox

# One-time multi-gigabyte integration test for all local model packs
A1_LIVE_MODEL_TESTS=1 swift test --disable-sandbox --filter LiveModelTests

# Reproduce the public diagnostic and all three stages
make benchmark

# Score keyed evaluator output; duplicate IDs and malformed records fail validation
swift run a1-bench predictions.jsonl --stage raw
swift run a1-bench predictions.jsonl --stage basic
swift run a1-bench predictions.jsonl --stage vedu
```
