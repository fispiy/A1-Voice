# Mac release checklist

Use an Apple silicon Mac with the build prerequisites in the [README](../README.md#build-from-source). A developer build is for local testing. Never publish it as a signed release.

1. Start from a clean checkout. Run `make verify`, `make check-benchmarks` and `node integrations/vscode/a1-spoken-line/test.cjs`.
2. Configure a **Developer ID Application** identity with a private key and an authorized [notarytool Keychain profile](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution). Keep credentials outside Git.
3. Set `A1_SIGN_IDENTITY` to the full Developer ID Application identity and `A1_NOTARY_PROFILE` to the profile name. Run `make package`. This signs the bundled libraries and app, submits and staples the app, then signs, submits and staples the DMG.
4. Run `./scripts/check-release.sh outputs/A1-Voice.dmg`. Stop on any failure. Compare the printed SHA-256 with the release asset digest.
5. Download the exact staged artifact in Safari on a fresh Mac without Xcode. Keep quarantine intact. Drag to Applications, eject, launch and check Spotlight. Verify permission prompts, speech-only setup, offline relaunch and a physical press and release.
6. Use unsent drafts and empty files in Gmail, Codex, VS Code and a browser IDE. Check exact text, automatic Python formatting, single insertion, undo, cancellation, recovery after focus changes, and upgrade from the prior build. Record OS, hardware, app versions and failures before promoting the release.
