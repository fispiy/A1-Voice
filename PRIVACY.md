# Privacy architecture

A1 Voice has no accounts, analytics, advertising, crash-upload SDK, remote database, or hosted inference endpoint.

- Temporary microphone audio is deleted after transcription or cancellation.
- Transcription, cleanup, editing, app context, and vocabulary stay on-device.
- Secure text fields are rejected before recording starts.
- Optional history bodies are AES-GCM encrypted with a private 32-byte key in A1's local Application Support folder. A1 sets owner-only permissions and requests macOS backup exclusion for both files when it opens the store. Processes running as the same user can access both files. Earlier backups and third-party copies may still exist.
- Network access is limited to explicit model installation. A1 has no runtime inference, telemetry, or update service.
- Some editors receive text via the general macOS clipboard. Other clipboard tools may observe it. A1 attempts to restore the previous readable clipboard items only while A1 still owns the clipboard. A paste event alone does not verify insertion.
- A1 keeps up to five held drafts in memory for recovery. Resolve a draft before starting another session at capacity. Held drafts disappear when the app quits. The latest unverified paste is separately available for up to two minutes or until replaced. These recovery features work even when saved history is off.
- The optional history database stores application, time, word count and style as metadata separately from encrypted transcript text.
