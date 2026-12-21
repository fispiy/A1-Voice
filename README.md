# A1 Voice

![A1 Voice — offline dictation for Apple silicon Macs](assets/benchmarks/a1-voice.png)

Press **Option + Space**, speak, then press it again. A1 transcribes on your Mac and checks the destination before inserting text. If the field changes, you can recover the draft. No account, subscription or word limit.

**Developer alpha** · Apple silicon · macOS 15 or later · [Build from source](#build-from-source) · [Privacy](PRIVACY.md)

## How A1 compares

![Mac desktop comparison. A1 is free and works offline once set up. Wispr Flow has a weekly free limit and needs internet. Willow includes unlimited Mini and offers offline dictation with Pro. Each competitor’s individual Pro plan costs $12 monthly with annual billing.](assets/benchmarks/cost-comparison.png)

A1 requires a local build and a one-time model download. Wispr Flow and Willow have free tiers. Willow’s free desktop plan switches to Mini once you use up your weekly allocation of Pro words. Offline mode on Mac requires a model download and a qualifying plan.

Checked December 21, 2026 · [Flow plans](https://wisprflow.ai/pricing) · [Flow connectivity](https://docs.wisprflow.ai/articles/4048537120-what-to-expect-from-flow-accuracy-and-known-limitations) · [Willow plans](https://willowvoice.com/pricing) · [Willow offline access](https://help.willowvoice.com/en/articles/12854184-willow-pricing-plans-overview)

### How accurate is it?

On **151 public English clips**, raw speech recognition had a **20.31% word error rate**. Running cleanup on every clip reduced it to **19.97%**. Replaying A1’s selective cleanup rule gave an estimated **20.14%** with 25 cleanup calls. A new test set is needed to confirm the tradeoff.

![A1 word error rates and cleanup call counts for raw speech, selective cleanup and full cleanup](assets/benchmarks/pipeline-quality.png)

<details>
<summary>Wispr Flow and Willow on the Voice Arena leaderboard</summary>

[Voice Arena](https://voicearena.com/dictation-bench) reports how often a majority of five AI judges considered a draft usable without edits. On the 757-clip benchmark, Wispr Flow (Canto-2) scored 83.49% and Willow Voice 76.75%. A1 has no equivalent result. A literal word error rate cannot establish which app people would edit less.

![Voice Arena judged Zero Edit Rate on 150 public and 607 private clips. No comparable score for A1.](assets/benchmarks/external-benchmark-context.png)

</details>

<details>
<summary>Where cleanup helped and how long it took</summary>

Full cleanup lowered character edit counts on 8 clips, raised them on 3 and left the count unchanged on 140. Median speech recognition took 151 ms. Median cleanup took 420 ms, reaching 2,693 ms at the 95th percentile. These are separate warm stage timings. The delay from releasing the key to seeing the text still needs measurement.

![Effect of full cleanup on 151 clips. The selective rule would skip 126 calls.](assets/benchmarks/cleanup-impact.png)

![Median and 95th percentile stage timings. Recognition took 151 and 418 ms. Cleanup took 420 and 2,693 ms.](assets/benchmarks/stage-latency.png)

[Full report](docs/BENCHMARK-REPORT-2026-12-20.md) · [Results](benchmarks/results/a1-151-pipeline-summary.json) · [Protocol](benchmarks/README.md)

</details>

## Build from source

Use an Apple silicon Mac with macOS 15+, Xcode with Swift 6.2 and Git. Allow space for build files and voice packs. Rebuilding the bundled Metal library requires the Metal toolchain.

```sh
git clone https://github.com/fispiy/A1-Voice.git
cd A1-Voice
brew install create-dmg
make test
make package
open "outputs/A1-Voice.dmg"
```

1. Open A1 Voice from the menu bar. Install **Basic Dictation** (about 600 MB) and grant Microphone and Accessibility access.
2. Click in a blank TextEdit document. Press **Option + Space**, say “Let’s meet at three,” then press the shortcut again. With hold-to-talk enabled, release to finish.
3. Review before inserting in a browser. To edit selected text, install the optional Creator Pack, select text and press **Control + Option + Space**. Review the replacement before applying it.

Shortcuts are configurable. History is optional and stored locally with encryption. Secure fields and terminals are blocked.

## Languages and models

Choose automatic recognition or a manual hint for [25 languages](docs/MULTILINGUAL.md). English cleanup applies to manual English or confidently detected English. For other languages, A1 keeps the transcript in the spoken language.

| Task | Model | Runtime | Model license |
| --- | --- | --- | --- |
| Speech recognition | Parakeet TDT v3 | FluidAudio / Core ML | CC-BY-4.0 |
| Optional English cleanup | Vedu Scribe 0.8B | MLX Swift | Apache-2.0 |
| Optional selection editing | Qwen 3.5 2B 4-bit | MLX Swift | Apache-2.0 family |

<details>
<summary>What has been tested across languages?</summary>

One synthetic sentence each in 22 languages yielded 13 exact matches in each mode and 19 correct automatic text-language identifications. Estonian, Latvian and Maltese were untested. Native-speaker validation is pending.

![Synthetic language test, 13 of 22 exact in manual mode, 13 of 22 automatic, 19 of 22 language IDs correct](assets/benchmarks/multilingual-smoke.png)

</details>

## Development

```sh
make verify             # tests, release build, resources and privacy scan (requires rg)
make benchmark          # a new licensed diagnostic run under work/benchmarks
make multilingual-smoke # local synthetic voice check
python3 benchmarks/scripts/check-publication.py
make charts             # checked snapshots; Python 3, Inkscape, ImageMagick, fontconfig and Inter
```

Benchmark runs are separate from published snapshots. Review new results, update the inputs and captions together, then regenerate the figures.

[Source and reproducibility](SOURCE.md) · [Research](RESEARCH.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [GPL-3.0-or-later](LICENSE). Models and datasets retain their own licenses.
