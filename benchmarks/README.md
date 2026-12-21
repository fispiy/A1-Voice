# A1 benchmark lab

The release question is concrete: on the same audio and references, does A1 require no more editing than Wispr Flow and Willow, and is it fast enough to disappear into the writing flow?

## Public diagnostic set

The downloadable [Voice Arena Dictation Dataset](https://huggingface.co/datasets/VoiceArena/Dictation_Dataset) currently contains 151 clips from 71 speakers. The current leaderboard describes 150 scored public clips plus 607 private clips after quality review. Until Voice Arena publishes or confirms the scored public ID manifest, A1's 151-row run is a separate diagnostic experiment—not a reproduction of the public leaderboard. Record dataset revision, clip IDs, and hashes; do not guess which row was excluded. The CC-BY-NC-4.0 data is not bundled with or used to train the distributed app.

Score with Voice Arena's official [AMEND](https://github.com/VoiceArenaAI/AMEND) package and retain the raw output for every clip. Also run `a1-bench` for deterministic exact match, character error, and word error. Do not compare A1's raw character error to leaderboard AMEND; AMEND measures the edits a judge says are actually necessary.

## Fair competitor run

1. Use one Mac, one audio route, the same identified files, and a clean text destination. Label the unmatched 151-row set separately from the official 150-row score.
2. Record app version, model/plan, date, network state, microphone route, warm/cold state, and every failure.
3. Run A1, the current Wispr Flow release, and the current Willow release through the official playback harness. Do not hand-dictate or reuse vendor-provided scores for the direct comparison.
4. Capture final text only after the app reports completion. Do not correct output.
5. Run each failed capture once more and preserve both attempts; publish the predeclared retry rule.
6. Score blind, publish JSONL/CSV outputs where dataset and product terms permit, and bootstrap by speaker for 95% intervals.

Cloud apps can change without a version change. Every competitor result therefore needs a timestamp. Vendor-authored benchmarks belong in a separate evidence column from independent or directly reproduced runs.

## Local model tournament

Run the same suite for each candidate stack before changing A1's default:

| ASR | Cleanup | Purpose |
| --- | --- | --- |
| Parakeet TDT v3 | deterministic only | ASR baseline |
| Parakeet TDT v3 | Vedu Scribe 0.8B | default candidate |
| Whisper large-v3-turbo (MLX/WhisperKit) | Vedu Scribe 0.8B | accuracy alternative |
| Parakeet TDT v3 | Qwen 2B constrained cleanup | general-model control |

Track ZER, AMEND, WER, character error, entity accuracy, self-correction accuracy, hallucinated additions, numeric preservation, median/p95 stop-to-final latency, peak memory, model bytes, and energy impact. A candidate wins only if its quality gain is statistically credible and it stays usable on an M1/16 GB Mac.

## Claim gate

A1 may make a noninferiority claim only after predeclaring a practical margin and evaluating paired outputs on the same clips. Resample speakers with all their paired clips together and recompute pooled metrics. For higher-is-better ZER, the lower confidence bound of `A1 − comparator` must clear the negative margin. Overlapping individual intervals do not prove parity. The historical 151-row references (Wispr Flow 80.8%, Willow 77.5%) stay secondary; only the official scored manifest and private evaluation can support leaderboard comparisons.

`competitor-baselines.json` records sources and dates. It is evidence metadata, not an A1 result.

## Synthetic multilingual smoke test

`make multilingual-smoke` uses installed macOS voices to exercise manual hints, Parakeet automatic mode, non-Latin scripts, cleanup bypass and post-ASR text language identification. It is deliberately labeled synthetic and may not be used as native-speaker accuracy evidence. The configuration and every sentence are checked in; outputs are placed under `work/`.
