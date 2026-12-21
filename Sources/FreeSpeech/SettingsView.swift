import Combine
import AppKit
import ApplicationServices
import AVFoundation
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var section: Page? = .dictation

    private enum Page: String, CaseIterable, Identifiable {
        case dictation = "Dictation", shortcuts = "Shortcuts", vocabulary = "Vocabulary"
        case history = "History", models = "Voice packs", privacy = "Privacy"
        var id: Self { self }
        var icon: String {
            switch self {
            case .dictation: return "waveform"
            case .shortcuts: return "keyboard"
            case .vocabulary: return "text.book.closed"
            case .history: return "clock"
            case .models: return "arrow.down.circle"
            case .privacy: return "hand.raised"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    A1Logo(size: 26)
                    Text("A1 Voice").font(.headline)
                }.padding(.horizontal, 16).padding(.top, 20)
                List(Page.allCases, selection: $section) { page in
                    Label(page.rawValue, systemImage: page.icon).tag(page)
                }.listStyle(.sidebar)
                if model.pendingDraft != nil {
                    Button("Review held draft") { section = .dictation }
                        .padding(.horizontal, 14).padding(.bottom, 14)
                }
            }.frame(width: 182)
            Divider()
            Group {
                switch section ?? .dictation {
                case .dictation: DictationPage(model: model) { section = .shortcuts }
                case .shortcuts: ShortcutPage(model: model)
                case .history: HistoryView(model: model).padding(24)
                case .models: ModelsView(model: model)
                case .vocabulary: ScrollView { VocabularyView(model: model).padding(24) }
                case .privacy: ScrollView { PrivacyView(model: model).padding(24) }
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: model.pendingDraft?.id) { _, id in
            if id != nil { section = .dictation }
        }
    }
}

private struct DictationPage: View {
    @ObservedObject var model: AppModel
    let showShortcuts: () -> Void
    @State private var mic = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var trusted = AXIsProcessTrusted()
    private let permissionTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    @State private var sample = ""
    @FocusState private var practicing: Bool

    private var ready: Bool {
        model.corePack == .ready && trusted && mic == .authorized
    }

    private func refresh() {
        mic = AVCaptureDevice.authorizationStatus(for: .audio)
        trusted = AXIsProcessTrusted()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let draft = model.pendingDraft {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(draft.title).font(.headline)
                            Text(draft.destination + " · " + draft.reason).foregroundStyle(.secondary)
                            Text(draft.text).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                            HStack {
                                Button("Copy and dismiss", action: model.copyPendingDraft)
                                Button("Discard", role: .destructive, action: model.discardPendingDraft)
                            }
                        }.padding(8)
                    }
                } else if model.recentSuccessfulText != nil {
                    Button("Copy last dictation", action: model.copyRecentSuccess)
                }
                if model.pendingEditReplacement != nil || model.pendingInsertionText != nil {
                    Label("Review your draft in the floating panel.", systemImage: "doc.text")
                }
                Text(ready ? "Dictation" : "Set up dictation").font(.title.bold())
                if ready { practice } else { setup }
                if let issue = model.dictationHotKeyError {
                    Text(issue).foregroundStyle(.secondary)
                    Button("Choose shortcuts", action: showShortcuts)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(28)
        }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refresh()
        }
        .onReceive(permissionTimer) { _ in refresh() }
    }

    @ViewBuilder private var setup: some View {
        Text("A1 turns speech into text on this Mac. Start with one voice pack.")
            .foregroundStyle(.secondary)
        PackRow(title: "Basic Dictation", subtitle: "Download once to dictate offline.",
                size: "About 600 MB", state: model.corePack, action: model.installCorePack)
        microphonePicker
        if model.corePack == .ready {
            if mic != .authorized {
                Label("Microphone", systemImage: "mic").font(.headline)
                Text("A1 listens while you dictate.").foregroundStyle(.secondary)
                if mic == .notDetermined {
                    Button("Allow microphone") {
                        Task { @MainActor in
                            _ = await AVCaptureDevice.requestAccess(for: .audio)
                            refresh()
                        }
                    }.buttonStyle(.borderedProminent)
                } else if mic == .restricted {
                    Text("Microphone access is restricted on this Mac. Contact its administrator.")
                } else {
                    Button("Open Microphone settings") { model.openPrivacySettings(.microphone) }
                }
            } else if !trusted {
                Label("Accessibility", systemImage: "accessibility").font(.headline)
                Text("Allow A1 to check the selected text and insert your words in the focused field.")
                Button("Enable Accessibility") {
                    let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                    _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                    refresh()
                }.buttonStyle(.borderedProminent)
                Button("Open Accessibility settings") { model.openPrivacySettings(.accessibility) }
                Text("Running from \(Bundle.main.bundleURL.path)")
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Button("Check again") { refresh() }.buttonStyle(.link)
        }
    }

    @ViewBuilder private var practice: some View {
        Label("Ready offline", systemImage: "checkmark.circle")
        if model.recentSuccessfulText != nil, !model.firstUseComplete {
            GroupBox("One last safety check") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Return to the destination and press Command–Z once. The inserted sentence should disappear without changing anything else.")
                        .foregroundStyle(.secondary)
                    Button("Undo worked — finish setup", action: model.confirmFirstUseUndo)
                        .buttonStyle(.borderedProminent)
                }
                .padding(6)
            }
        }
        if model.dictationHotKeyError == nil {
            HStack {
                Text(model.hotKeyBehavior == .hold ? "Hold to talk" : "Press to start and stop")
                Spacer()
                Button(model.dictationShortcut.label, action: showShortcuts)
            }
        }
        Divider()
        Picker("Spoken language", selection: $model.speechLanguage) {
            ForEach(SpeechLanguagePreference.allCases) { lang in Text(lang.title).tag(lang) }
        }
        microphonePicker
        Picker("Writing style", selection: $model.selectedProfile) {
            ForEach(WritingProfile.allCases) { profile in Text(profile.title).tag(profile) }
        }
        Text("Last language · " + model.detectedLanguageLabel).font(.caption).foregroundStyle(.secondary)
        Text("Try a sentence").font(.headline)
        Text("Click in the field and dictate “Let’s meet at three.” Use the menu bar if your shortcut is unavailable.")
            .foregroundStyle(.secondary)
        TextEditor(text: $sample)
            .focused($practicing)
            .padding(8).frame(height: 102)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).stroke(practicing ? Color.accentColor : Color.secondary.opacity(0.4)))
            .accessibilityLabel("Practice dictation")
    }

    @ViewBuilder private var microphonePicker: some View {
        Picker("Microphone", selection: $model.microphonePreference) {
            Text("Automatic · \(AudioCapture.resolvedInputDeviceName(preferredUID: nil))")
                .tag("automatic")
            ForEach(model.inputDevices) { device in
                Text(device.name + (device.isBluetooth ? " · Bluetooth" : "")).tag(device.id)
            }
        }
        if model.microphonePreference == "automatic",
           AudioCapture.inputDevices().contains(where: { $0.isBluetooth }),
           model.resolvedInputDevice?.isBuiltIn == true {
            Text("AirPods stay available for music; A1 uses the Mac microphone to avoid Bluetooth clipping and call-quality audio.")
                .font(.caption).foregroundStyle(.secondary)
        } else if model.resolvedInputDevice?.isBluetooth == true {
            Label("Bluetooth microphones may clip the first word and reduce accuracy. Automatic is recommended.",
                  systemImage: "exclamationmark.triangle")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ShortcutPage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        Form {
            SwiftUI.Section("Dictation") {
                LabeledContent("Shortcut") {
                    ShortcutRecorder(shortcut: $model.dictationShortcut).frame(width: 170)
                }
                Picker("Behavior", selection: $model.hotKeyBehavior) {
                    ForEach(AppModel.HotKeyBehavior.allCases) { Text($0.title).tag($0) }
                }
                if let issue = model.dictationHotKeyError {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            SwiftUI.Section("Edit selection") {
                LabeledContent("Shortcut") {
                    ShortcutRecorder(shortcut: $model.editingShortcut).frame(width: 170)
                }
                Text("Requires the optional Creator Pack.").foregroundStyle(.secondary)
                if let issue = model.editingHotKeyError {
                    Label(issue, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                }
            }
            Text("Click a shortcut, then press a modifier by itself, a modifier-and-key combination, or an F-key. macOS-reserved shortcuts are reported as unavailable.")
                .font(.caption).foregroundStyle(.secondary)
            SwiftUI.Section("Floating control") {
                Picker("Position", selection: $model.overlayPlacement) {
                    ForEach(AppModel.OverlayPlacement.allCases) { placement in
                        Text(placement.title).tag(placement)
                    }
                }
                Text("Choose a side if the bottom control covers the field you are using.")
                    .foregroundStyle(.secondary)
                Toggle("Confirm before inserting in browsers", isOn: $model.confirmBrowserInsertions)
                Text("Off by default. A1 still revalidates the focused app and control immediately before inserting.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }
}

private struct ModelsView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Voice packs").font(.title.bold())
                PackRow(title: "Basic Dictation", subtitle: "Speech recognition in 25 languages",
                        size: "About 600 MB", state: model.corePack, action: model.installCorePack)
                Divider()
                Text("Optional").font(.headline)
                PackRow(title: "Cleanup Pack", subtitle: "Clean up English dictation",
                        size: "About 535 MB", state: model.cleanupPack, action: model.installCleanupPack)
                PackRow(title: "Creator Pack", subtitle: "Edit selected text by voice",
                        size: "About 1.4 GB", state: model.creatorPack, action: model.installCreatorPack)
            }.padding(28)
        }
    }
}

private struct PackRow: View {
    let title: String
    let subtitle: String
    let size: String
    let state: AppModel.PackState
    let action: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.headline)
                    Text(subtitle).foregroundStyle(.secondary)
                    Text(size).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                switch state {
                case .ready: Label("Ready", systemImage: "checkmark.circle")
                case .installed: Label("Installed", systemImage: "internaldrive")
                case .installing: ProgressView("Preparing…").controlSize(.small)
                case .notInstalled: Button("Download", action: action).buttonStyle(.borderedProminent)
                case .failed: Button("Retry", action: action)
                }
            }
            if case .failed(let message) = state {
                Label("The pack could not be prepared. Check your connection and free disk space, then retry.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                DisclosureGroup("Technical details") {
                    Text(message).font(.caption.monospaced()).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.padding(.vertical, 6)
    }
}

private struct VocabularyView: View {
    @ObservedObject var model: AppModel
    var body: some View { VStack(alignment: .leading, spacing: 16) { Text("Personal Vocabulary").font(.largeTitle.bold()); Text("Add names, products, technical terms, or acronyms—one per line. They stay local.").foregroundStyle(.secondary); TextEditor(text: $model.vocabularyText).font(.body.monospaced()).padding(10).frame(minHeight: 300).background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12)); Button("Save vocabulary", action: model.saveVocabulary).buttonStyle(.borderedProminent).tint(A1Brand.cobalt) } }
}

private struct HistoryView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Local History").font(.largeTitle.bold())
                Spacer()
                Toggle("Save", isOn: $model.historyEnabled).toggleStyle(.switch)
                if !model.history.isEmpty {
                    Button("Clear", role: .destructive, action: model.clearHistory)
                }
            }
            Text("Transcript text is encrypted with a key stored in your Mac Keychain.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text("When saving is on, A1 also stores the destination app, time, writing style, and word count locally.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let historyError = model.historyError {
                Label(historyError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if model.history.isEmpty {
                ContentUnavailableView(
                    "No dictations yet",
                    systemImage: "waveform",
                    description: Text("Your recent local dictations will appear here."))
            } else {
                ScrollView {
                    LazyVStack(spacing: 9) {
                        ForEach(model.history) { item in
                            Button { model.copy(item.text) } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(item.text)
                                        .lineLimit(3)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    HStack {
                                        Text(item.application)
                                        Text("•")
                                        Text(item.profile.capitalized)
                                        Spacer()
                                        Text(item.createdAt, style: .relative)
                                    }
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                }
                                .padding(12)
                                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 12))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .onAppear { model.loadHistoryIfNeeded() }
    }
}

private struct PrivacyView: View {
    @ObservedObject var model: AppModel
    var body: some View { VStack(alignment: .leading, spacing: 18) { Text("Private by architecture").font(.largeTitle.bold()); Label("Models run on your Neural Engine and GPU", systemImage: "cpu"); Label("No account, analytics, ads, or cloud processing", systemImage: "network.slash"); Label("Secure text fields are always ignored", systemImage: "lock.fill"); Label("Audio is deleted immediately after transcription", systemImage: "waveform.badge.minus"); Divider(); PermissionRow(title: "Microphone", detail: "Capture speech") { model.openPrivacySettings(.microphone) }; PermissionRow(title: "Accessibility", detail: "Read selection and insert text") { model.openPrivacySettings(.accessibility) } } }
}

private struct PermissionRow: View {
    let title: String; let detail: String; let action: () -> Void
    var body: some View { HStack { VStack(alignment: .leading) { Text(title).fontWeight(.medium); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); Button("Open Settings", action: action) }.padding(.vertical, 3) }
}
