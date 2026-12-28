# Install A1 Voice

A1 Voice runs on Apple silicon Macs with macOS 15 or later. Transcription stays on your Mac after the one-time voice-pack download.

## Install the signed release

1. Quit any older copy of A1. [Download A1 Voice 0.4.11](https://github.com/fispiy/A1-Voice/releases/download/v0.4.11/A1-Voice.dmg).
2. Open **A1-Voice.dmg**, drag **A1 Voice** onto **Applications** and eject the disk image.
3. Launch **A1 Voice** from Applications. Choose **Speech only** to start small, or download all three packs. A1 shows a percentage when the download reports progress, then prepares the model locally. Press **⌘,** to open Settings in the same window.

If dragging does not copy the app, select **A1 Voice** inside the disk image and press **⌘C**. Press **⇧⌘A** in Finder to open Applications, then **⌘V**. Eject the image before opening the installed copy.

The app and DMG are signed by **John Sellers (6DY9K9A299)** and notarized by Apple. Xcode is unnecessary for the downloaded app. The original v0.3.2 installer predates notarization. Replace it with this version.

<details>
<summary>Verify the v0.4.11 download</summary>

Run <code>shasum -a 256 ~/Downloads/A1-Voice.dmg</code>. The expected SHA-256 is <code>47784b1ed7c0eebbdbdecb00dd96e9c0c2e73e129fb6acdd66391b32e5001b92</code>.

</details>

**If you see a malware or damage warning, stop.** Do not override the alert or disable security protections. Record the exact wording, source URL, version and macOS version. See [Apple’s explanation of Mac alerts](https://support.apple.com/en-us/102445).

## Voice packs and permissions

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

Accessibility permission belongs to the exact installed application. Moving from a development build to the Developer ID release may require granting permission again.

## Build it yourself

See [Build from source](../README.md#build-from-source). No paid dependency, account, API key, or cloud service is required.
