# Install A1 Voice

A1 Voice runs on Apple silicon Macs with macOS 15 or later. Transcription stays on your Mac after the one-time voice-pack download.

## Install

1. [Download the latest DMG](https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg) from [A1 Voice releases](https://github.com/fispiy/A1-Voice/releases). Check the filename and version before opening it.
2. Open the disk image and drag **A1 Voice** to **Applications**. Eject the disk image.
3. Open A1 Voice from Finder → Applications.

## First open

The v0.3.2 community build is not notarized. [Apple changed first-open behavior in macOS 15](https://developer.apple.com/news/?id=saqachfa). Control-click no longer overrides Gatekeeper.

If macOS blocks an unverified developer, stop and check the download source. Only if you trust the build and can verify its origin, review the app-specific notice in **System Settings → Privacy & Security** after the attempted launch. Follow [Apple’s guidance](https://support.apple.com/en-us/102445) on whether to use **Open Anyway**. Keep Gatekeeper enabled. Stop if the alert reports damage or malware. If uncertain, wait for a notarized build.

For **v0.3.2 only**, the [release asset](https://github.com/fispiy/A1-Voice/releases/tag/v0.3.2) is 14,198,436 bytes. Compare the output of `shasum -a 256 ~/Downloads/A1-Voice.dmg` with the value published by GitHub for that asset. The matching value below checks the downloaded bytes. It does not provide Apple notarization.

```
420d914495a99260ef88472955cb977869da6198b81f3b29833d26a0c340f431
```

## Source builds with unified setup

Choose **Download A1 Voice** once. The three local components install in order. You can start dictating when speech recognition is ready. Retry after a failed stage from Downloads. Completed stages stay installed. A smaller **Speech only** choice includes recognition, basic formatting and exact commands. Free-form rewriting requires the editor model.

Allow Microphone when ready. **Record draft** saves text inside A1 without requiring Accessibility. Choose **Enable text insertion** to open Privacy & Security. If A1 is absent from Accessibility, use the add button to select the copy in Applications, then switch it on. Return to A1 and use **Check again**. The app checks permission on activation and when attempting insertion. No app can grant itself permission.

## Setup for the v0.3.2 DMG

Install **Basic Dictation** (about 600 MB) once. Microphone lets A1 capture speech. Accessibility lets A1 inspect the target and insert text. Return to A1 after granting each permission. Use **Check again** if needed. Once the model is ready, try a sentence in a blank TextEdit document before enabling optional packs.

## Dictate

Click a normal text field, hold the shortcut displayed by A1, speak, then release to transcribe and insert. The initial shortcut is **Option + Space**; you can record another shortcut or select toggle behavior in **Shortcuts**.

Start with TextEdit if you want to confirm setup before using a browser or Electron app. Password fields and terminal prompts are intentionally blocked.

## If macOS still shows the old copy

1. Quit every running copy of A1 Voice.
2. Remove old copies from Applications and Downloads, then install the newest DMG again.
3. In System Settings → Privacy & Security → Accessibility, remove old A1 entries and add `/Applications/A1 Voice.app` if necessary.
4. Turn its switch on, reopen A1 from Applications, and click **Check again**.

Accessibility permission belongs to the exact installed application. Replacing an ad-hoc signed development build can make macOS ask again; a future notarized release will make this smoother.

## Build it yourself

See [Build from source](../README.md#build-from-source). No paid dependency, account, API key, or cloud service is required.
