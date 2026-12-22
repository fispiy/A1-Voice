# A1 Voice benchmarks

## The short version

A1's published diagnostic contains 151 downloadable English recordings from the public Voice Arena data. The run evaluates speech recognition, deterministic formatting, and optional model cleanup separately.

| Pipeline | Word error rate | Cleanup calls |
| --- | ---: | ---: |
| Raw speech recognition | 20.31% | 0 |
| Selective cleanup replay | 20.14% | 25 |
| Cleanup on every clip | 19.97% | 151 |

Lower word error rate is better. Full cleanup improved character edit count on 8 recordings, damaged it on 3, and left it unchanged on 140. The selective rule avoided 126 cleanup calls while retaining part of the measured accuracy gain.

![Pipeline quality on the 151-clip diagnostic](assets/benchmarks/pipeline-quality.png)

These results are diagnostic evidence, not proof that A1 matches a commercial dictation app. The selective result is a replay on the same data used to study the rule and needs confirmation on a fresh holdout set.

## Speed

| Warm pipeline stage | Median | 95th percentile |
| --- | ---: | ---: |
| Speech recognition | 151 ms | 418 ms |
| Cleanup | 420 ms | 2,693 ms |

![Median and p95 stage latency](assets/benchmarks/stage-latency.png)

The timings exclude recording, model startup, destination inspection, and text insertion. They must not be described as the delay a person experiences after releasing the shortcut. Stop-to-insert measurement remains a release gate. [Collect release-to-verified-write timings locally](benchmarks/DELIVERY.md).

## What the numbers mean

- **Word error rate (WER):** word substitutions, deletions, and insertions divided by reference words. Lower is better.
- **Character edit count:** the number of single-character edits needed to reach the reference. It is used here to identify which clips cleanup improved or damaged.
- **Median:** the middle observed result.
- **p95:** 95% of results were at or below this value; it exposes the slow tail better than an average.
- **Selective cleanup:** A replay selected clips with correction cues or missing final punctuation. Runtime behavior also depends on language and model readiness.

## Evidence and reproducibility

- [Complete engineering report](docs/BENCHMARK-REPORT-2026-12-20.md)
- [Published aggregate results](benchmarks/results/a1-151-pipeline-summary.json)
- [Per-recording diagnostics](benchmarks/results/a1-151-case-deltas.csv)
- [Dataset, licensing, and run protocol](benchmarks/README.md)
- [Product comparison sources](benchmarks/config/presentation.json)

Corpus audio and text are not redistributed in this repository. The evaluator rejects duplicate IDs and malformed records. Checked summaries contain aggregate and non-text per-ID deltas so the run can be audited without republishing the corpus.

```sh
# Fast deterministic tests
swift test --disable-sandbox

# Reproduce all three stages after obtaining the licensed public corpus
make benchmark

# Validate the committed publication files
make check-benchmarks

# Score keyed evaluator output
swift run a1-bench predictions.jsonl --stage raw
swift run a1-bench predictions.jsonl --stage basic
swift run a1-bench predictions.jsonl --stage vedu
```

## Competitor context

[Voice Arena's dictation benchmark](https://voicearena.com/dictation-bench) uses majority judgments from five AI graders to measure whether a draft needs edits. That Zero Edit Rate is not the same metric as literal WER. The current public/private leaderboard also includes recordings unavailable in this checkout, so A1's diagnostic cannot be ranked beside it honestly.

A defensible comparison requires the same audio, scoring protocol, application versions, hardware conditions, and speaker-clustered holdout. Until that work is complete, releases must not claim parity with Wispr Flow, Willow, or another product.

## 1.0 quality gates

The predeclared gates are:

- Zero Edit Rate ≥82% on a directly comparable evaluation
- character edit rate ≤0.5%
- self-correction accuracy ≥90%
- vocabulary accuracy ≥97%
- no answered transcript questions
- stop-to-insert ≤1.2 seconds p95 on an M1 Mac with 16 GB memory
- insertion success ≥99.5% across native, browser, and Electron fixtures

Live multi-gigabyte model checks are opt-in:

```sh
A1_LIVE_MODEL_TESTS=1 swift test --disable-sandbox --filter LiveModelTests
```
