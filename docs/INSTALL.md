# Install A1 Voice

A1 Voice runs on Apple silicon Macs with macOS 15 or later. Transcription stays on your Mac after the one-time voice-pack download.

## Before installing

The current GitHub DMG (v0.3.2) failed Gatekeeper assessment. Apple’s distribution check also identified a runtime search path into Xcode. The source now bundles the Swift library. A notarized release is still pending.

**If you see a malware or damage warning, stop.** Do not override the alert or disable security protections. Record the exact wording, source URL, version and macOS version. See [Apple’s explanation of Mac alerts](https://support.apple.com/en-us/102445).

For now, [build from reviewed source](../README.md#build-from-source) or wait for a release marked Developer ID signed and notarized. Once available, drag the app to Applications, eject the image and launch from Applications. Only then grant permissions.

## Source builds with unified setup

Choose **Download A1 Voice** once. The three local components install in order. You can start dictating when speech recognition is ready. Retry after a failed stage from Downloads. Completed stages stay installed. A smaller **Speech only** choice includes recognition, basic formatting and exact commands. Free-form rewriting requires the editor model.

Allow Microphone when ready. **Record draft** saves text inside A1 without requiring Accessibility. Choose **Enable text insertion** to open Privacy & Security. If A1 is absent from Accessibility, use the add button to select the copy in Applications, then switch it on. Return to A1 and use **Check again**. The app checks permission on activation and when attempting insertion. No app can grant itself permission.

## Dictate

Click a normal text field, hold the shortcut displayed by A1, speak, then release to transcribe and insert. The initial shortcut is **Option + Space**; you can record another shortcut or select toggle behavior in **Shortcuts**.

Start with TextEdit if you want to confirm setup before using a browser or Electron app. Password fields and terminal prompts are intentionally blocked.

## If macOS still shows the old copy

1. Quit every running copy of A1 Voice.
2. Eject A1 disk images and confirm which copy you intend to keep before removing duplicates.
3. In System Settings → Privacy & Security → Accessibility, remove old A1 entries and add `/Applications/A1 Voice.app` if necessary.
4. Turn its switch on, reopen A1 from Applications, and click **Check again**.

Accessibility permission belongs to the exact installed application. Replacing an ad-hoc signed development build can make macOS ask again; a future notarized release will make this smoother.

## Build it yourself

See [Build from source](../README.md#build-from-source). No paid dependency, account, API key, or cloud service is required.
