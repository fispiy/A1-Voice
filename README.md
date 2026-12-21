# A1 Voice

**Your words. Your Mac.** A1 Voice is a free, GPL-licensed, local-first dictation and voice-editing app for Apple-silicon Macs. Press **Option–Space** to dictate into a supported text field. Select text and press **Command–Option–Space** to edit it with a local model.

Application code is licensed under GPL-3.0-or-later.

## What works

- Parakeet v3 speech recognition through FluidAudio/Core ML
- Vedu Scribe cleanup and optional Qwen editing through MLX
- Global Option–Space toggle
- Floating voice capsule with live audio level
- App-aware profiles for email, chat, notes, and code
- Selected-text voice editing with Command–Option–Space
- Destination-validated direct insertion with recoverable drafts when safety cannot be established
- AES-GCM encrypted SQLite history and Keychain key storage
- Secure-field blocking and personal vocabulary
- No account, telemetry, subscription, or runtime network service

## Build and run

```sh
chmod +x scripts/package.sh
./scripts/package.sh
open "outputs/A1 Voice.app"
```

Grant Microphone and Accessibility permissions when macOS asks. Install the Core Voice Pack once; dictation then works offline and reloads automatically on future launches.

## Privacy boundary

A1 uses downloadable open model weights and native local runtimes. No cloud inference or silent network fallback is implemented. See [PRIVACY.md](PRIVACY.md).

## Known MVP limits

- macOS 15+ and Apple silicon
- English is the quality-gated language for the first release
- Hotkeys are fixed during the alpha; toggle and hold-to-talk behaviors are available, and registration failures are surfaced in the app
- Clipboard-only fields, terminals, and destinations that change while processing hold a local draft instead of writing automatically
- Basic dictation plus cleanup requires approximately 1.1 GB; the optional Creator Pack adds approximately 1.4 GB

## Benchmark

`swift run a1-bench predictions.jsonl` emits literal exact-match rate, character error rate, word error rate, and failures from keyed evaluator output. It does not label literal equality as judged Zero Edit Rate. See [BENCHMARKS.md](BENCHMARKS.md).
