<p align="center"><img src="Resources/A1-logo.svg" width="112" alt="A1 Voice logo"></p>

<h1 align="center">A1 Voice</h1>

<p align="center"><strong>Your words. Your Mac.</strong><br>A free, open-source dictation and voice-editing app with entirely local inference.</p>

<p align="center">
  <a href="LICENSE"><img alt="GPL-3.0-or-later" src="https://img.shields.io/badge/license-GPL--3.0--or--later-2e52fa"></a>
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-12213a">
  <img alt="Apple silicon" src="https://img.shields.io/badge/Apple-silicon-8b45e7">
  <img alt="local inference" src="https://img.shields.io/badge/inference-local-1b9a6c">
</p>

A1 records from a global shortcut, transcribes with Parakeet/Core ML, optionally cleans English speech with a guarded local model, and inserts only after revalidating the destination. There is no account, subscription, telemetry, advertising or inference API.

> Developer alpha. The architecture is working and extensively regression-tested; native-speaker multilingual validation and broader real-application field coverage are still in progress.

## The experience

- Dictate from a customizable global shortcut with toggle or hold-to-talk behavior.
- See an edge-mounted voice capsule, live audio level and clear processing state.
- Transcribe 25 European languages with automatic or manual language selection.
- Preserve non-English and uncertain transcripts without English-only rewriting.
- Edit selected prose or code by voice through an original/replacement review panel.
- Revalidate app, process, window, control, range, surrounding context and write result.
- Require explicit destination confirmation in browsers, where a reused field can hide a tab or conversation switch.
- Recover the complete draft when insertion or cleanup cannot be proven safe.
- Keep optional history encrypted locally with an AES-GCM key in Keychain.

## Install from source

Requirements: Apple-silicon Mac, macOS 15+, Xcode command-line tools and several gigabytes for optional model packs.

```sh
git clone git@github.com:fispiy/A1-Voice.git
cd A1-Voice
make test
make package
open "outputs/A1 Voice.app"
```

Grant Microphone and Accessibility permissions. Install the Core Voice Pack from Settings once. Explicit install actions may download pinned open model files; later app launches reload installed packs in offline-only mode.

Default shortcuts are Option–Space for dictation and Control–Option–Space for selected-text editing. Both can be changed in Settings.

## Measured pipeline

The completed public diagnostic contains all 151 downloadable Voice Arena clips. It is not the official private leaderboard and uses literal exact/CER/WER scoring, not judged Zero Edit Rate.

![Pipeline word error rate](assets/benchmarks/pipeline-quality.svg)

![Cleanup outcome analysis](assets/benchmarks/cleanup-impact.svg)

Raw Parakeet measured 20.31% WER; Vedu on every clip measured 19.97%; the shipped evidence-gated route measured 20.14% while bypassing Vedu on 126 of 151 clips. Full Vedu improved 8 clips, damaged 3 and left 140 unchanged by character-edit distance. See the [full diagnostic report](docs/BENCHMARK-REPORT-2026-12-20.md), [machine-readable summary](benchmarks/results/a1-151-pipeline-summary.json) and [benchmark protocol](benchmarks/README.md).

![Measured stage latency](assets/benchmarks/stage-latency.svg)

## Competitor evidence boundary

Wispr Flow and Willow publish or appear in judged benchmark results that are methodologically different from A1's literal metrics. A1 does not subtract or rank unlike measurements. A valid parity claim requires current competitor builds on the same clips and audio path, blind scoring and speaker-clustered intervals.

![External benchmark context](assets/benchmarks/external-benchmark-context.svg)

Both products currently offer free tiers and paid plans; A1 itself has no recurring fee.

![Recurring individual cost](assets/benchmarks/cost-comparison.svg)

Pricing snapshot and primary links are stored in [`benchmarks/config/presentation.json`](benchmarks/config/presentation.json). Confirm current vendor pricing before making a purchasing decision.

## Models and languages

| Task | Default | Runtime | License |
| --- | --- | --- | --- |
| Speech recognition | NVIDIA Parakeet TDT v3 | FluidAudio / Core ML | CC-BY-4.0 |
| English transcript cleanup | Vedu Scribe 0.8B | MLX Swift | Apache-2.0 |
| Selected-text editing | Qwen 3.5 2B 4-bit | MLX Swift | Apache-2.0 family |

Phase 1 multilingual transcription is implemented for Parakeet's documented 25 languages. Global coverage through an optional Whisper large-v3-turbo pack and multilingual cleanup are researched, not silently bundled. See [multilingual architecture and roadmap](docs/MULTILINGUAL.md).

![Synthetic multilingual smoke test](assets/benchmarks/multilingual-smoke.svg)

The first wiring smoke run used 22 installed macOS synthetic voices: 13/22 automatic transcripts were literal exact matches and post-ASR text language identification matched 19/22. It also exposed an automatic Greek `<unk>` decoder token; A1 now retries once with the detected script hint and refuses any remaining decoder control token. Synthetic voices are not native-speaker evidence.

## Build, test and benchmark

```sh
make build       # debug build
make test        # 84 tests; live model tests are opt-in
make verify      # tests, release build, resources and privacy scan
make benchmark   # download licensed diagnostic data and create an immutable run
make multilingual-smoke # reproducible local synthetic wiring check
make charts      # regenerate checked SVG figures from checked result JSON
```

The evaluator preserves raw ASR, deterministic output, Vedu candidate/final output, decision, language and separate stage timing. It rejects duplicate IDs and refuses to overwrite a run.

## Privacy and legal boundary

Audio and inference stay on the Mac after explicit pack installation. Secure fields and terminals are refused. A1 does not send email or execute dictated code; it writes text into a verified destination. Read [privacy](PRIVACY.md), [research and legal notes](RESEARCH.md), [third-party notices](THIRD_PARTY_NOTICES.md) and [source/reproducibility](SOURCE.md).

Application code is GPL-3.0-or-later. Model and dataset licenses remain their own. Contributions should preserve local inference, test assertions and evidence labels.
