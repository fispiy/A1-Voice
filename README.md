# A1 Voice

![A1 Voice — Your voice. Your words. Free.](assets/a1-hero.png)

**Free, open-source dictation for Apple silicon Macs.** Press your dictation shortcut, speak, and release. It starts as **Option + Space**, but you can record any shortcut and choose hold-to-talk or toggle in A1. Speech stays on your Mac and appears in the focused field. No account, subscription, or word limit.

[**Download for Mac**](https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg) · [Installation](docs/INSTALL.md) · [Benchmarks](#benchmarks) · [Privacy](PRIVACY.md)

**Developer alpha** · macOS 15+ · Apple silicon · Current release uses separate voice packs

The [v0.3.2 community build](https://github.com/fispiy/A1-Voice/releases/tag/v0.3.2) is not Apple-notarized. Read the [first-open guidance](docs/INSTALL.md#first-open) before installing.

![A1 Voice listening. The home window shows the shortcut, language, microphone, writing style and sample history.](assets/product/home-listening.png)

## Start dictating

**From source** · Choose **Download A1 Voice** once for speech, English cleanup and selection editing (about 2.5 GB combined). A smaller speech-only option is available. With Microphone alone, you can record a draft in A1, edit it and copy it. Enable Accessibility to insert text into other apps.

**From the v0.3.2 disk image**

1. Open the disk image, drag **A1 Voice** to **Applications** and eject the image.
2. Launch the installed app. Download **Basic Dictation** once and allow Microphone and Accessibility when prompted.
3. Click in a blank TextEdit document. Hold your displayed shortcut, say “Let’s meet at three,” and release. Press **Command + Z** to check Undo.

<details>
<summary>See setup, shortcuts and voice editing</summary>

| First launch | Ready to dictate |
| --- | --- |
| ![Basic Dictation and permissions](assets/product/setup.png) | ![A1 home window](assets/product/home.png) |

- Choose hold-to-talk or toggle and record your preferred shortcut.
- Set the microphone explicitly or let Automatic prefer the built-in mic when you use Bluetooth headphones.
- Install the optional Creator Pack for selection editing. Review the replacement before applying it.
- Turn on encrypted local history if you want to revisit earlier dictations.

Secure fields and terminals are blocked. Some editors use the system clipboard. See [how delivery works](PRIVACY.md).

</details>

## Focus-aware dictation

The default **Auto** floating-control position avoids the active field and caret when macOS exposes their bounds. A1 captures the destination before showing its overlay, refuses to insert into itself, and uses a compact copy-only review when a field cannot be revalidated safely.

In a verified source editor, A1 detects the active language from the filename or editor language control and sends recognized code commands through a deterministic grammar instead of prose cleanup. This works in native editors and recognized browser IDEs while excluding terminals, output panes, and ordinary webpages.

## Dictating code

Python, JavaScript, TypeScript, Swift, Rust, and Go syntax is built in and adds no model download. Choose the language in **Style** for an untitled file. If A1 cannot verify the editor or language, it keeps the original words rather than guessing or executing anything.

| You say | Python writes |
| --- | --- |
| “my list equals one two three” | `my_list = [1, 2, 3]` |
| “print my list” | `print(my_list)` |
| “dictionary a equals a one b two” | `dictionary_a = {"a": 1, "b": 2}` |
| “define class knight” | `class Knight:` |
| “define self init” after the class header | `def __init__(self):` with class indentation |
| “for x in range of y, new line, print x” | a two-line loop with indentation |

The same spoken structures produce idiomatic syntax for the other supported languages. The optional local [VS Code fallback](integrations/vscode/a1-spoken-line/README.md) can convert a supported command that was inserted as literal speech.

## Benchmarks

On **151 public English recordings**, running cleanup on every clip lowered word error rate by **0.34 percentage points**. Replaying a selective rule on the same recordings skipped **126 of 151** model calls and preserved half of the reduction in word edits.

![Cleanup off, 20.31% word error with zero calls. Selective replay, 20.14% with 25 calls. Every clip, 19.97% with 151 calls. Warm speech recognition took 151 ms median and 418 ms at p95.](assets/benchmarks/dictation-snapshot.png)

The selective result is an estimate on the data used to choose the rule. We still need a fresh test set and real measurements from shortcut release to text insertion. [See outcomes, latency and raw numbers](BENCHMARKS.md).

### How does A1 compare on Mac?

| App | Free dictation | Offline on Mac | Individual Pro¹ |
| --- | --- | --- | ---: |
| **A1 Voice** | No word limit | Yes, after setup | No fee |
| [Wispr Flow](https://wisprflow.ai/pricing) | Weekly limit | [Requires internet](https://docs.wisprflow.ai/articles/4048537120-what-to-expect-from-flow-accuracy-and-known-limitations) | $12/mo |
| [Willow](https://willowvoice.com/pricing) | 2,000 Pro words/week, then unlimited Mini | [Pro model download](https://help.willowvoice.com/en/articles/12854184-willow-pricing-plans-overview) | $12/mo |

¹ USD monthly equivalent with annual billing, checked December 21, 2026. A1 is a developer alpha. A1 has no comparable judged accuracy score against either app. [Comparison protocol](benchmarks/README.md#fair-competitor-run).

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

- The 0.4.6 source passes 158 Swift tests, 23 VS Code integration tests, 92 editor-adapter contract tests, and 127 spoken-code goldens. Opt-in live-model and hardware-dependent checks may skip when their prerequisites are unavailable.
- The 151-clip diagnostic and checked result files are committed for review.
- Remaining 1.0 work includes notarized distribution, paired holdout evaluation, live stop-to-insert measurement, native-speaker multilingual evaluation, and ≥99.5% insertion success across the application matrix.

[Source and reproducibility](SOURCE.md) · [Research](RESEARCH.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [GPL-3.0-or-later](LICENSE)
