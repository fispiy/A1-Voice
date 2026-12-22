# Spoken code and global language plan

This document records the implementation direction and the sources that are legally suitable for research. A1 remains local, account-free, telemetry-free, and usable without any optional download.

## Product architecture

- Keep the application and compact 25-language Parakeet pack as the default installation.
- Offer broader speech engines as removable, optional packs. Show the network download, installed disk size, memory guidance, languages/scripts, license, and benchmark status before installation.
- Choose an installed engine locally from the manual language preference or detected language. Never translate unless the user explicitly asks.
- Apply formatting only after destination detection: code grammar in a verified source editor, email formatting in Mail/Gmail/Outlook compose contexts, message formatting in chat composers, and neutral formatting elsewhere.
- Keep deterministic transformations conservative. An unrecognized code phrase remains ordinary dictation instead of guessed code.

## Sources reviewed

### Serenade

Serenade's application, code engine, training pipeline, and corpus-generation tooling are published under Apache License 2.0. Its design validates three useful ideas: editor language detection, a structured command grammar, and generation of spoken/code training pairs from parsed source. A1's Swift grammar is an independent implementation; no Serenade source was copied.

- https://github.com/serenadeai/serenade
- https://serenade.ai/blog/open-sourcing-serenade/
- https://serenade.ai/docs/

### Mozilla Common Voice

Common Voice language datasets are released under CC0. They are suitable for accent, microphone, demographic, and noisy-environment evaluation, subject to the current Mozilla Data Collective access and datasheet requirements.

- https://common-voice.github.io/common-voice-docs/en/datasets/
- https://commonvoice.mozilla.org/

### FLEURS

FLEURS provides parallel speech evaluation material for 102 languages. It is useful for measuring language identification, script preservation, and cross-language ASR quality. Its dataset card and applicable license must be captured with any benchmark artifact.

- https://huggingface.co/datasets/google/fleurs
- https://arxiv.org/abs/2205.12446

### WhisperKit

WhisperKit is the leading candidate for an optional global Apple-silicon pack. Published work reports compressed large-v3-turbo artifacts around 0.6 GB, compared with roughly 1.6 GB uncompressed. A1 will not add this dependency until license review and measurements cover accuracy, real-time factor, peak memory, cold start, mixed-language speech, and older Apple silicon.

- https://github.com/argmaxinc/WhisperKit
- https://openreview.net/forum?id=6lC3MPFbVg

## Spoken-code coverage

The initial closed grammar supports print statements, loops, newline/indent commands, assignments, numeric and identifier lists, quoted strings, booleans/null values, arithmetic, comparisons, conditions, imports, returns, function declarations, calls, and comments. Python, JavaScript, TypeScript, Swift, Rust, and Go render language-specific syntax where the intent is unambiguous.

Next verification work:

1. Build a licensed spoken-code acceptance corpus from hand-authored commands plus Apache-2.0-compatible grammar ideas.
2. Record multiple speakers, accents, microphones, AirPods/music conditions, and natural paraphrases.
3. Score command intent accuracy separately from raw word error rate.
4. Validate generated snippets with language parsers; never execute dictated code.
5. Add editor plugins only if accessibility insertion cannot provide reliable cursor, language, and undo behavior.
