import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var section: Section = .home
    enum Section: String, CaseIterable { case home = "Home", history = "History", vocabulary = "Vocabulary", models = "Local Models", privacy = "Privacy" }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) { A1Logo(size: 38); VStack(alignment: .leading, spacing: 0) { Text("A1 Voice").font(.headline); Text("Your words. Your Mac.").font(.caption).foregroundStyle(.secondary) } }.padding(.bottom, 20)
                ForEach(Section.allCases, id: \.self) { item in
                    Button { section = item } label: { Label(item.rawValue, systemImage: icon(item)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 11).padding(.vertical, 9).background(section == item ? A1Brand.cobalt.opacity(0.13) : .clear, in: RoundedRectangle(cornerRadius: 10)) }.buttonStyle(.plain)
                }
                Spacer(); Label("100% on-device", systemImage: "lock.fill").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }.padding(20).frame(width: 190).background(Color(nsColor: .controlBackgroundColor).opacity(0.6))
            Group { switch section { case .home: HomeView(model: model); case .history: HistoryView(model: model); case .vocabulary: VocabularyView(model: model); case .models: ModelsView(model: model); case .privacy: PrivacyView(model: model) } }
                .padding(30).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }.background(LinearGradient(colors: [Color(nsColor: .windowBackgroundColor), A1Brand.cobalt.opacity(0.035)], startPoint: .top, endPoint: .bottom))
    }
    private func icon(_ section: Section) -> String { switch section { case .home: "sparkles"; case .history: "clock"; case .vocabulary: "text.book.closed"; case .models: "cpu"; case .privacy: "lock.shield" } }
}

private struct HomeView: View {
    @ObservedObject var model: AppModel
    @State private var practiceText = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack { VStack(alignment: .leading, spacing: 6) { Text("Say it. A1 writes it.").font(.system(size: 29, weight: .bold, design: .rounded)); Text("Private dictation and voice editing in supported Mac text fields.").foregroundStyle(.secondary) }; Spacer(); A1Logo(size: 72) }
            HStack(spacing: 14) { ShortcutCard(keys: model.dictationShortcut.label, title: "Dictate", detail: "Start or finish anywhere", color: A1Brand.cobalt); ShortcutCard(keys: model.editingShortcut.label, title: "Edit selection", detail: "Select text, then speak", color: A1Brand.coral) }
            HStack {
                Picker("Dictation shortcut", selection: $model.dictationShortcut) {
                    ForEach(HotKeyChoice.allCases) { Text($0.label).tag($0) }
                }
                Picker("Editing shortcut", selection: $model.editingShortcut) {
                    ForEach(HotKeyChoice.allCases) { Text($0.label).tag($0) }
                }
            }
            Picker("Dictation shortcut behavior", selection: $model.hotKeyBehavior) {
                ForEach(AppModel.HotKeyBehavior.allCases) { behavior in
                    Text(behavior.title).tag(behavior)
                }
            }
            .pickerStyle(.segmented)
            HStack {
                Picker("Spoken language", selection: $model.speechLanguage) {
                    ForEach(SpeechLanguagePreference.allCases) { language in
                        Text(language.title).tag(language)
                    }
                }
                .frame(maxWidth: 320)
                Spacer()
                Text(model.detectedLanguageLabel).font(.caption).foregroundStyle(.secondary)
            }
            Text("Automatic keeps Parakeet's native language detection. Manual choices apply FluidAudio's script filter. English cleanup runs only for manual English or confidently detected English; other speech is inserted without translation.")
                .font(.caption).foregroundStyle(.secondary)
            if let hotKeyError = model.hotKeyRegistrationError {
                Label(hotKeyError, systemImage: "keyboard.badge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("Practice safely in A1").font(.headline)
                TextEditor(text: $practiceText)
                    .frame(minHeight: 72, maxHeight: 110)
                    .padding(8)
                    .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 10))
                Text("Click in this field, then use the dictation shortcut. A1 still requires macOS Microphone and Accessibility permission to capture and insert safely.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack { VStack(alignment: .leading) { Text("Current destination").font(.caption).foregroundStyle(.secondary); Text(model.activeApplication).font(.headline) }; Spacer(); Picker("Writing style", selection: $model.selectedProfile) { ForEach(WritingProfile.allCases) { Text($0.title).tag($0) } }.frame(width: 170) }.padding(14).background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 14))
            if model.corePack != .ready { ModelCallout(title: "Install Basic Dictation", detail: "Parakeet v3 speech recognition", state: model.corePack, action: model.installCorePack) }
            else {
                HStack { Label("Basic dictation ready offline", systemImage: "checkmark.seal.fill").foregroundStyle(.green); Spacer(); Button(model.isListening ? "Stop & insert" : "Try dictation", action: model.toggleDictation).buttonStyle(.borderedProminent).tint(A1Brand.cobalt) }
                if model.cleanupPack != .ready {
                    ModelCallout(title: "Install Local Cleanup", detail: "Vedu Scribe punctuation and disfluency cleanup", state: model.cleanupPack, action: model.installCleanupPack)
                }
            }
            if let draft = model.pendingDraft {
                VStack(alignment: .leading, spacing: 9) {
                    Label(draft.title, systemImage: "exclamationmark.shield.fill").font(.headline)
                    Text("\(draft.destination) · \(draft.reason)")
                        .font(.caption).foregroundStyle(.secondary)
                    ScrollView {
                        Text(draft.text).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }.frame(maxHeight: 130)
                    HStack {
                        Button("Copy and dismiss", action: model.copyPendingDraft)
                        Button("Discard", role: .destructive, action: model.discardPendingDraft)
                    }
                }
                .padding(14)
                .background(A1Brand.coral.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
            }
            if model.pendingDraft == nil, model.recentSuccessfulText != nil {
                Button("Copy recent successful dictation", action: model.copyRecentSuccess)
                    .font(.caption)
            }
            if let original = model.pendingEditOriginal, let replacement = model.pendingEditReplacement {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Edit review is open beside the original app", systemImage: "rectangle.on.rectangle")
                        .font(.headline)
                    Text("Keep the source field focused and use Apply or Cancel in the nonactivating review panel. Original: \(original.count) characters; replacement: \(replacement.count) characters.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(14)
                .background(A1Brand.cobalt.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
            }
            Text("A1 never sends your microphone audio, transcript, selected text, or app context to a server.").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct ShortcutCard: View {
    let keys: String; let title: String; let detail: String; let color: Color
    var body: some View { VStack(alignment: .leading, spacing: 10) { Text(keys).font(.system(size: 20, weight: .bold, design: .rounded)).padding(.horizontal, 12).padding(.vertical, 7).background(color.opacity(0.13), in: RoundedRectangle(cornerRadius: 9)); Text(title).font(.headline); Text(detail).font(.caption).foregroundStyle(.secondary) }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(.background.opacity(0.7), in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(color.opacity(0.18))) }
}

private struct ModelCallout: View {
    let title: String; let detail: String; let state: AppModel.PackState; let action: () -> Void
    var body: some View { HStack(spacing: 14) { Image(systemName: "arrow.down.circle.fill").font(.title).foregroundStyle(A1Brand.cobalt); VStack(alignment: .leading) { Text(title).font(.headline); Text(detail).font(.caption).foregroundStyle(.secondary) }; Spacer(); Button(state == .installing ? "Installing…" : "Install", action: action).disabled(state == .installing).buttonStyle(.borderedProminent).tint(A1Brand.cobalt) }.padding(16).background(A1Brand.cobalt.opacity(0.07), in: RoundedRectangle(cornerRadius: 16)) }
}

private struct ModelsView: View {
    @ObservedObject var model: AppModel
    var body: some View { VStack(alignment: .leading, spacing: 18) { Text("Local Models").font(.largeTitle.bold()); Text("Download once, then disconnect. Models live in your user Application Support folder.").foregroundStyle(.secondary); PackRow(title: "Basic Dictation", subtitle: "Parakeet v3 transcription; works without an editing model", size: "≈ 600 MB", state: model.corePack, action: model.installCorePack); PackRow(title: "Cleanup Pack", subtitle: "Vedu Scribe punctuation and disfluency cleanup", size: "≈ 535 MB", state: model.cleanupPack, action: model.installCleanupPack); PackRow(title: "Creator Pack", subtitle: "Qwen 2B for selected-text, email, and code editing", size: "≈ 1.4 GB", state: model.creatorPack, action: model.installCreatorPack); Divider(); Text("No API keys. No metered calls. No subscription.").font(.headline).foregroundStyle(A1Brand.cobalt) } }
}

private struct PackRow: View {
    let title: String; let subtitle: String; let size: String; let state: AppModel.PackState; let action: () -> Void
    var body: some View { HStack { VStack(alignment: .leading, spacing: 5) { Text(title).font(.headline); Text(subtitle).foregroundStyle(.secondary); Text(size).font(.caption).foregroundStyle(.secondary) }; Spacer(); if state == .ready { Label("Installed", systemImage: "checkmark.circle.fill").foregroundStyle(.green) } else { Button(state == .installing ? "Installing…" : "Install", action: action).disabled(state == .installing) } }.padding(16).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14)) }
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
