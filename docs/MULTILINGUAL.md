# Multilingual architecture and roadmap

Status: Phase 1 implemented on 2026-12-20; later phases researched but not shipped as defaults.

## Phase 1: native Parakeet support

A1 exposes exactly the 25 languages in NVIDIA's Parakeet TDT v3 model card: Bulgarian, Croatian, Czech, Danish, Dutch, English, Estonian, Finnish, French, German, Greek, Hungarian, Italian, Latvian, Lithuanian, Maltese, Polish, Portuguese, Romanian, Slovak, Slovenian, Spanish, Swedish, Russian and Ukrainian.

Automatic mode passes no language hint, preserving Parakeet's native audio-language behavior. A manual preference passes FluidAudio's `Language` value. FluidAudio documents this as script-aware decoder token filtering, not full language conditioning. This distinction matters: a Latin-script hint can reduce incompatible script tokens, but it cannot reliably separate every language that shares Latin script.

After ASR, Natural Language identifies the returned text for UI reporting and cleanup routing. It does not replace audio-language detection. A1 runs the English-specific deterministic/Vedu path only for manual English or automatic English detected at confidence 0.80 or higher. Other and uncertain outputs remain byte-for-byte ASR text apart from insertion handling. A1 never translates.

This is transcription support, not a claim that all 25 languages have been independently quality-verified. Native-speaker benchmark evidence is still required.

### Synthetic wiring evidence

A reproducible smoke run exercised 22 languages for which this Mac had matching system voices; Estonian, Latvian and Maltese were unavailable. Manual and automatic modes each produced 13 literal exact transcripts. Natural Language classification of the returned text matched 19/22, confusing short Lithuanian, Slovenian and Ukrainian output with Slovak, Romanian and Russian respectively. This classifier is used conservatively for cleanup routing, not as a claim of audio-language truth.

Automatic Greek initially emitted a literal `<unk>` token while the manual Greek script hint did not. A1 now detects decoder control tokens, retries automatic transcription once with the detected supported language's script filter, and fails safely if a control token remains. The repeat automatic Greek output contained no control token.

The checked result is `benchmarks/results/a1-multilingual-synthetic-smoke.json`. Run `make multilingual-smoke` to create a fresh immutable local run. System TTS is useful for wiring and script preservation only; it cannot substitute for accents, code-switching, background noise or native-speaker evaluation.

## Phase 2 candidates

Qwen 3.5 2B is Apache-2.0 and multilingual, but generative fluency is not enough to establish safe transcript cleanup. It must pass per-language tests for names, numbers, negation, correction intent and code-switching before activation.

A lower-risk candidate is a non-generative punctuation model. Horizon Labs' `punctuation-restoration-small` is Apache-2.0, covers 88 languages, and changes punctuation rather than words; an independently converted Core ML int8 artifact exists. A1 should reproduce the conversion from pinned source and verify hashes rather than trusting an unreviewed conversion as a release dependency.

Locale-aware dates, currencies and numbers must be transformations over detected structured spans, never global English substitutions. Personal vocabulary should retain original script and locale. Mixed-language input should default to preservation.

## Phase 3 optional global pack

Whisper large-v3-turbo is MIT-licensed and lists 99 languages. WhisperKit provides an Apple-silicon Core ML runtime with streaming work, but the pack is much larger and slower than the default Parakeet route. The recommended design is an optional download with explicit engine selection and automatic fallback only when the requested language is outside Parakeet's 25.

Arabic and Hebrew require right-to-left insertion fixtures. Mandarin, Japanese, Korean and Hindi need native-script text controls, punctuation tests and input-method coexistence tests. Engine support does not imply cleanup support or translated A1 interface support.

## Verification matrix

For each language, publish native-speaker audio and consent/license metadata, raw ASR WER/CER, language-detection accuracy, entity/number preservation, latency, peak memory and mixed-language results. Report transcription, cleanup and interface translation as three separate capabilities.

Primary references:

- [NVIDIA Parakeet TDT v3 model card](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3)
- [FluidAudio token-language filter](https://github.com/FluidInference/FluidAudio/blob/main/Documentation/ASR/TokenLanguageFilter.md)
- [Qwen 3.5 2B model card](https://huggingface.co/Qwen/Qwen3.5-2B)
- [Horizon Labs punctuation restoration](https://huggingface.co/Horizon-Labs/punctuation-restoration-small)
- [Whisper large-v3-turbo model card](https://huggingface.co/openai/whisper-large-v3-turbo)
- [WhisperKit](https://github.com/argmaxinc/WhisperKit)
