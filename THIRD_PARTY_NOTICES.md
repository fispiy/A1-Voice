# Third-party notices

- FluidAudio — Apache-2.0 — local Core ML speech runtime.
- NVIDIA Parakeet TDT 0.6B v3 — CC-BY-4.0 — speech weights; © NVIDIA Corporation.
- MLX Swift / MLX Swift LM — MIT — local language-model runtime.
- `Resources/mlx.metallib` — generated from MLX Swift 0.31.4's MIT-licensed Metal sources by `scripts/build-metal.sh`.
- Vedu Scribe 0.8B — Apache-2.0 — cleanup weights derived from Qwen3.5.
- Qwen3.5 weights — Apache-2.0 — optional Creator Pack.
- Each model uses its own bundled tokenizer data and chat template. Vedu's Python-only tokenizer class label is handled by a revision-tested standard BPE fallback; no Qwen 2B tokenizer metadata is substituted.
- swift-huggingface / swift-transformers — Apache-2.0 — model acquisition and tokenization.
