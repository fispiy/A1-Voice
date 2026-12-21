# Privacy architecture

A1 Voice has no accounts, analytics, advertising, crash-upload SDK, remote database, or hosted inference endpoint.

- Temporary microphone audio is deleted after transcription or cancellation.
- Transcription, cleanup, editing, app context, and vocabulary stay on-device.
- Secure text fields are rejected before recording starts.
- Optional history bodies are AES-GCM encrypted with a key stored in Keychain.
- Network access is limited to explicit model installation. A1 has no runtime inference, telemetry, or update service.
- Clipboard fallback restores the previous string; direct Accessibility insertion is preferred.
