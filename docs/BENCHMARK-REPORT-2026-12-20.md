# A1 Voice 151-clip diagnostic report

Run date: 2026-12-20. Dataset: Voice Arena public Dictation Dataset, all 151 available rows. This is not the official 150-public/607-private leaderboard protocol.

## Results

| Stage | Exact | CER | WER |
| --- | ---: | ---: | ---: |
| Raw Parakeet | 7.95% | 11.07% | 20.31% |
| Deterministic cleanup | 7.95% | 11.07% | 20.31% |
| Vedu on every clip | 7.95% | 10.92% | 19.97% |
| Selective cleanup (retrospective) | — | 10.95% | 20.14% |

Full Vedu inference improved 8 clips, damaged 3 and left 140 unchanged by character-edit distance. The meaning guard accepted 70 candidates and rejected 81; 57 accepted candidates were text-identical. Median/p95 ASR time was 151/418 ms. Median/p95 Vedu time was 420/2,693 ms.

The shipped evidence gate invokes Vedu for explicit correction cues or absent final punctuation. A replay of the rule selected 25 clips and bypassed 126. This retained 42 of 52 fewer character edits (81%) and 11 of 22 fewer word edits (50%). The selected clips account for 29.027 seconds of the 99.510 seconds of measured full cleanup inference. This estimate excludes other stages and any live routing overhead. This is a post-hoc architecture optimization and must be confirmed on a new holdout before being treated as a general result.

A separate raw-ASR rerun under `/usr/bin/time -l` completed all 151 clips in 29.24 seconds with 166,772,736 bytes maximum resident set size (159.0 MiB). This measures the evaluator process with Parakeet loaded, not the full UI plus optional cleanup/editor packs.

Per-ID numeric deltas are in `benchmarks/results/a1-151-case-deltas.csv`; corpus text is intentionally not republished. Immutable raw predictions remain a local run artifact because the dataset is CC-BY-NC-4.0.

## Scientific boundary

The A1 figures are literal exact Levenshtein metrics. Voice Arena's published Wispr Flow and Willow figures use judged Zero Edit Rate/AMEND and are not directly subtractable. The repository therefore presents those values only as external context and does not calculate an A1 competitor delta.

Direct parity requires the same current app versions, same clips, same audio route, blind scoring, a predeclared retry rule and speaker-clustered confidence intervals. No such competitor run was performed in this cycle.

## Reproduction

```sh
make benchmark   # new local output under work/benchmarks
python3 benchmarks/scripts/check-publication.py
make charts      # redraw the checked snapshots, independent of the new run
```

The evaluator records raw ASR, deterministic output, Vedu candidate/final output, cleanup decision, detected language and separate stage timings. Output paths are immutable and duplicate manifest IDs fail validation.
