# A1 Voice

![A1 Voice — Your voice. Your words. Free.](assets/a1-hero.png)

**Free, open-source, local dictation for Apple silicon Macs.** Hold a shortcut, speak, release, and A1 inserts the words into the app you are using. No account, subscription, telemetry, cloud transcription, or word limit.

[Download for macOS](https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg) · [One-minute install guide](docs/INSTALL.md) · [Benchmarks](BENCHMARKS.md) · [Privacy](PRIVACY.md)

> **Developer alpha:** A1 is useful today, but it is not yet notarized and its live end-to-end reliability has not met the project's 1.0 gates. macOS 15+ and Apple silicon are required.

## Install in about a minute

1. Download and open [A1-Voice.dmg](https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg).
2. Drag **A1 Voice** onto the **Applications** folder in the installer window.
3. Eject the installer. In Finder → Applications, Control-click **A1 Voice**, choose **Open**, then confirm **Open**. This one-time step is needed because the community build is not yet Apple-notarized.
4. Install **Basic Dictation** in A1 and allow Microphone and Accessibility access.
5. Click a text field, hold **Option + Space**, speak, then release.

[Detailed installation and troubleshooting](docs/INSTALL.md). Never disable Gatekeeper to install A1.

## Made for everyday dictation

- **Fast hold-to-talk:** release the key to transcribe and insert; toggle mode is optional.
- **Works across Mac apps:** native, browser, and Electron text fields use guarded insertion with clipboard recovery.
- **AirPods-friendly:** automatic input keeps music in your AirPods while preferring the Mac microphone to avoid Bluetooth call-quality audio.
- **Your shortcuts:** record the key combination you want in Settings.
- **25 spoken languages:** choose a language or let Parakeet detect it. Non-English speech is never silently translated.
- **Private by design:** models and optional encrypted history stay on your Mac.

Secure fields and terminal prompts are intentionally blocked. Selection editing requires review before replacement.

## Designed to disappear into your Mac

A1 uses a quiet ink-and-white interface at rest. The voice gradient appears only while you are speaking, and the compact floating control stays close to the application receiving your words.

![A1 Voice home screen with local history and dictation controls](assets/product/home.png)

| Listening | First-time setup |
| --- | --- |
| ![A1 Voice listening with a live gradient waveform](assets/product/home-listening.png) | ![A1 Voice local setup for the voice pack and macOS permissions](assets/product/setup.png) |

The interface is native SwiftUI, supports light and dark appearances, respects Reduce Motion, and uses real local application state rather than embedded web views.

## Benchmarks, in plain English

The completed diagnostic uses **151 public English recordings**. These numbers measure pipeline stages, not the complete key-release-to-text experience.

| What was measured | Result |
| --- | ---: |
| Raw speech-recognition word error rate | **20.31%** |
| Word error rate after cleanup on every clip | **19.97%** |
| Estimated word error rate with selective cleanup | **20.14%** |
| Clips cleanup improved / damaged / left unchanged | **8 / 3 / 140** |
| Cleanup calls skipped by the selective rule | **126 of 151** |
| Speech recognition, median / p95 | **151 / 418 ms** |
| Cleanup, median / p95 | **420 / 2,693 ms** |

![Word error rates and cleanup call counts for the 151-clip diagnostic](assets/benchmarks/pipeline-quality.png)

The honest conclusion: cleanup provides a small aggregate accuracy gain, while selective cleanup removes most cleanup-model work. A1 does **not** yet have a directly comparable Voice Arena score, a paired competitor run, or a measured p95 stop-to-insert result. See [the readable benchmark report](BENCHMARKS.md) for definitions, limitations, per-stage evidence, and reproduction commands.

## Models and languages

| Task | Local model | Runtime | Model license |
| --- | --- | --- | --- |
| Speech recognition | Parakeet TDT v3 | FluidAudio / Core ML | CC-BY-4.0 |
| Optional English cleanup | Vedu Scribe 0.8B | MLX Swift | Apache-2.0 |
| Optional selection editing | Qwen 3.5 2B 4-bit | MLX Swift | Apache-2.0 family |

A1 supports automatic recognition or a manual hint for [25 European languages](docs/MULTILINGUAL.md). English cleanup runs only for manual English or confidently detected English. Other languages keep the spoken-language transcript. Native-speaker validation is still pending.

## Build from source

Use an Apple silicon Mac with macOS 15+, Xcode with Swift 6.2, Git, and enough disk space for local voice packs.

```sh
git clone https://github.com/fispiy/A1-Voice.git
cd A1-Voice
brew install create-dmg
make test
make package
open "outputs/A1-Voice.dmg"
```

Run the complete release verification with `make verify`. Benchmark reproduction is documented in [benchmarks/README.md](benchmarks/README.md).

## Project status

- **95 automated tests pass** in the 0.3.2 release build; five live-model or hardware tests were skipped in release verification.
- The 151-clip diagnostic and checked result files are committed for review.
- Remaining 1.0 work includes notarized distribution, paired holdout evaluation, live stop-to-insert measurement, native-speaker multilingual evaluation, and ≥99.5% insertion success across the application matrix.

[Source and reproducibility](SOURCE.md) · [Research](RESEARCH.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [GPL-3.0-or-later](LICENSE)
