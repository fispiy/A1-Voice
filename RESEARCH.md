# A1 Voice: product, model, and legal research

Research snapshot: 2026-12-20. This is engineering research, not legal advice.

## Product thesis

The useful pattern behind modern dictation products is not a particular competitor's UI: invoke speech from any app, provide immediate recording feedback, turn disfluent speech into deliberate writing, and insert the result safely. A1 implements that workflow with original code, copy, interaction design, and artwork.

The first release is deliberately narrow in platform scope: Apple-silicon Macs and macOS 15+. Parakeet transcription exposes its documented 25 European languages; English alone currently receives quality-gated cleanup. It includes app-aware dictation, personal vocabulary, selected-text voice editing, encrypted local history, an edge-mounted recording capsule, and local model management. Email support means drafting into the user's mail app; A1 never sends a message by itself.

## Local model stack

| Job | Default | Runtime | License | Why it was selected |
| --- | --- | --- | --- | --- |
| Speech recognition | Parakeet TDT v3 | FluidAudio / Core ML | CC-BY-4.0 weights | Strong English accuracy, fast Apple-silicon execution, timestamps, and a maintained native Swift runtime |
| Dictation cleanup | `heyvedu/vedu-scribe-0.8b` | MLX Swift | Apache-2.0 | Purpose-built dictation cleanup model with email/tone controls and vocabulary hints |
| Selected-text editing | `mlx-community/Qwen3.5-2B-4bit` | MLX Swift | Apache-2.0 family | Small local instruction model suitable for rewriting prose and code on 16 GB Macs |

Model files are downloaded directly to the user's machine during explicit pack installation. The application has no inference API, account, analytics SDK, advertising SDK, or transcript server. Once packs are installed, the core interaction is designed to work with networking disabled.

Model licenses are distinct from A1's GPL application license. Attribution and upstream links are recorded in `THIRD_PARTY_NOTICES.md`; distributors must preserve the applicable model notices.

## Quality strategy

Parity is a measurement program, not a launch claim. The public harness evaluates normalized exact match (Zero Edit Rate), character edit rate, WER, self-correction retention, vocabulary accuracy, hallucination/question-answering failures, end-to-end latency, and insertion reliability. Tests must include native AppKit controls, browsers, Electron editors, mail, chat, notes, and code editors.

The 1.0 gate is documented in `BENCHMARKS.md`. Before results meet that gate, builds remain alpha or beta. Evaluation prompts, predictions, revisions, hardware, model versions, and normalization rules should be published so results are reproducible.

## Privacy and security boundary

- Temporary audio is written to an app-owned, user-only Application Support scratch directory and removed immediately after transcription or cancellation; files owned by a dead process are removed on launch, with a one-hour age fallback for malformed legacy names.
- Transcript history is optional. When enabled, its text is AES-GCM encrypted in SQLite with a random key held in the user's Keychain.
- Accessibility context is read only when dictation/editing is invoked. Password and secure text fields are refused.
- A1 inserts only through a revalidated Accessibility text field. Clipboard fallback is disabled until app-specific tests can establish its outcome; unsupported destinations retain a recoverable in-memory draft.
- Browser dictation requires an explicit nonactivating destination confirmation because a browser may reuse one Accessibility element across tab, route, or conversation changes.
- Selected-text editing is bounded: the user selects text and speaks an instruction, then must approve an original/replacement preview. The original application, window, focused element, control role, range, and selection are checked again only at approval before replacement.

The privacy promise should be checked in release CI with a dependency review, binary network-entitlement inspection, and an offline end-to-end test. Open source makes the boundary auditable; it does not replace those checks.

## Legal boundary

The U.S. Copyright Office explains that copyright does not protect ideas, procedures, systems, methods of operation, program logic, algorithms, concepts, or layouts, although it can protect particular source code and expressive artwork or text. A1 therefore reimplements the general dictation workflow without copying competitor code, icons, screenshots, wording, or proprietary assets.

Trademark is separate. Preliminary searching found many uses of “FreeSpeech” in software, so that requested name was not adopted. “A1 Voice” is a working brand inspired by the First Amendment, not a claim of affiliation with a government or competitor. A professional clearance search is still appropriate before broad commercial distribution. Patent claims were not exhaustively searched.

The project must not scrape private services, bypass access controls, impersonate competitors, or incorporate leaked code/model data. Public documentation, open-source implementations, published model cards, and independently observed behavior are appropriate inputs.

## Primary references

- Wispr Flow documentation: <https://docs.wisprflow.ai/>
- Willow privacy documentation: <https://help.willowvoice.com/en/articles/12854269-how-willow-protects-your-data-and-privacy>
- FluidAudio: <https://github.com/FluidInference/FluidAudio>
- Vedu Scribe model card: <https://huggingface.co/heyvedu/vedu-scribe-0.8b>
- MLX Swift LM: <https://github.com/ml-explore/mlx-swift-lm>
- Voice Arena: <https://github.com/Voice-Arena/voice-arena>
- U.S. Copyright Office Circular 31: <https://www.copyright.gov/circs/circ31.pdf>
- USPTO likelihood of confusion: <https://www.uspto.gov/trademarks/search/likelihood-confusion>
