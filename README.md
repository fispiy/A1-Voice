![A1 Voice — Your voice. Your words. Free.](assets/a1-hero.png)

<p align="center"><strong>Offline dictation for Apple silicon Macs</strong><br>
macOS 15+ · 25 spoken languages · No subscription · No word limit</p>

<p align="center"><a href="https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg"><strong>Download for Mac ↓</strong></a> · <a href="docs/INSTALL.md">Installation</a> · <a href="#dictating-code">Voice to code</a> · <a href="#benchmarks">Benchmarks</a> · <a href="PRIVACY.md">Privacy</a></p>

<p align="center">v0.4.11 · Developer ID signed and notarized by Apple · <a href="https://github.com/fispiy/A1-Voice/releases/tag/v0.4.11">Release notes</a></p>

Hold your shortcut, speak, and release. A1 transcribes on your Mac and puts the result in the focused editor. You can also record a draft without giving A1 access to other apps.

![A1 Voice listening. The home window shows the shortcut, language, microphone, writing style and sample history.](assets/product/home-listening.png)

## Start dictating

Open the DMG, drag **A1 Voice** into **Applications**, eject the disk image and launch A1 from Applications.

1. **Choose a voice pack.** Start with speech recognition alone or add English cleanup and selection editing. The full set uses about 2.5 GB.
2. **Allow Microphone** to record. Allow Accessibility if you want direct insertion.
3. **Try a sentence in TextEdit.** Hold the shortcut shown on Home and say “Let’s meet at three.” Release to insert. Press ⌘Z to undo.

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
| “dictionary A equals one B equals two” | `dictionary = {"a": 1, "b": 2}` directly in a verified editor with automatic insertion enabled |
| “dictionary a equals a one b two” (review) | `dictionary_a = {"a": 1, "b": 2}` |
| “define class knight” | `class Knight:` |
| “define self init” after the class header (review) | `def __init__(self):` with class indentation |
| “for x in range of y, new line, print x” | a two-line loop with indentation |

On main, “print hello world” in a named source file produces the following statements. C and Java support is limited to literal printing. Use the C standard I/O header and place Java statements inside a method.

| File | Output |
| --- | --- |
| main.py | `print("Hello World")` |
| main.c | `puts("Hello World");` |
| Main.java | `System.out.println("Hello World");` |

The optional local [VS Code fallback](integrations/vscode/a1-spoken-line/README.md) can convert a supported command that was inserted as literal speech.

## Benchmarks

**$0 per month · 25 transcription languages · No account or cloud inference.** Start with the speech pack. Add English cleanup only if the extra processing is worth it to you.

| What we measured on 151 public English clips | Result |
| --- | --- |
| Warm recognition time per recording | 151 ms median · 418 ms at the 95th percentile |
| Word error rate, lower is better | 20.31% raw → 19.97% with full cleanup |
| Character edits after cleanup | 8 clips improved · 3 worsened · 140 unchanged |
| Extra time for cleanup | 420 ms median per recording |

Recognition timing excludes startup, recording and pasting. In a separate replay, selective cleanup skipped 126 of 151 model calls and reached 20.14% word error rate.

![Cleanup off, 20.31% word error with zero calls. Selective replay, 20.14% with 25 calls. Every clip, 19.97% with 151 calls. Warm speech recognition took 151 ms median and 418 ms at p95.](assets/benchmarks/dictation-snapshot.png)

The selective result is an estimate on the data used to choose the rule. We still need a fresh test set and real measurements from shortcut release to text insertion. [See outcomes, latency and raw numbers](BENCHMARKS.md).

**How does A1 compare with Willow and Wispr Flow?** We have not tested all three on the same recordings. [See the comparison protocol](benchmarks/README.md#fair-competitor-run).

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

| Check | Latest local result |
| --- | --- |
| Swift suite with offline models | 166 passed · 4 skipped · 0 failed |
| Optional VS Code extension | 23 passed |
| Mac distribution | Swift runtime bundled · [App and DMG notarized](docs/RELEASE.md) |

- The 151-clip diagnostic and checked result files are committed for review.
- Remaining 1.0 work includes paired holdout evaluation, live stop-to-insert measurement, native-speaker multilingual evaluation, and ≥99.5% insertion success across the application matrix.

[Source and reproducibility](SOURCE.md) · [Research](RESEARCH.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Third-party notices](THIRD_PARTY_NOTICES.md) · [GPL-3.0-or-later](LICENSE)
