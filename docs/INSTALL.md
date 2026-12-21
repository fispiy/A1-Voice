# Install A1 Voice

A1 Voice runs on Apple silicon Macs with macOS 15 or later. Transcription stays on your Mac after the one-time voice-pack download.

## Install in about a minute

1. [Download A1 Voice.dmg](https://github.com/fispiy/A1-Voice/releases/latest/download/A1-Voice.dmg).
2. Open the download and drag **A1 Voice** onto the **Applications** folder shown beside it.
3. Eject the A1 Voice disk image. Open Finder → Applications, then Control-click **A1 Voice** and choose **Open**.
4. If macOS explains that it cannot verify the developer, choose **Open**. A1 is an open-source community build and is not yet Apple-notarized.
5. In A1, install **Basic Dictation**, then allow Microphone and Accessibility access when asked.

Do not run A1 from the mounted disk image. The line at the bottom of A1's setup page should begin with `Running from /Applications/`.

## Dictate

Click a normal text field, hold **Option + Space**, speak, then release to transcribe and insert. You can change the shortcut and hold/toggle behavior in **Shortcuts**.

Start with TextEdit if you want to confirm setup before using a browser or Electron app. Password fields and terminal prompts are intentionally blocked.

## If macOS still shows the old copy

1. Quit every running copy of A1 Voice.
2. Remove old copies from Applications and Downloads, then install the newest DMG again.
3. In System Settings → Privacy & Security → Accessibility, remove old A1 entries and add `/Applications/A1 Voice.app` if necessary.
4. Turn its switch on, reopen A1 from Applications, and click **Check again**.

Accessibility permission belongs to the exact installed application. Replacing an ad-hoc signed development build can make macOS ask again; a future notarized release will make this smoother.

## Build it yourself

See [Build from source](../README.md#build-from-source). No paid dependency, account, API key, or cloud service is required.
