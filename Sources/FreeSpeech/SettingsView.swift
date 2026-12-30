import AppKit
import ApplicationServices
import AVFoundation
import Combine
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @State private var lastPage: Page = .home
    private var page: Page {
        get { model.showingPreferences ? .settings : lastPage }
        nonmutating set {
            model.showingPreferences = newValue == .settings
            if newValue != .settings { lastPage = newValue }
        }
    }
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)

    private enum Page: String, CaseIterable, Identifiable {
        case home = "Home"
        case vocabulary = "Vocabulary"
        case style = "Style"
        case shortcuts = "Shortcuts"
        case packs = "Downloads"
        case settings = "Settings"

        var id: Self { self }
        var icon: String {
            switch self {
            case .home: return "house"
            case .vocabulary: return "text.book.closed"
            case .style: return "text.alignleft"
            case .shortcuts: return "keyboard"
            case .packs: return "arrow.down.to.line"
            case .settings: return "slider.horizontal.3"
            }
        }
    }

    private var ready: Bool {
        model.corePack == .ready && microphone == .authorized
    }

    var body: some View {
        Group {
            if ready || model.showingPreferences {
                appShell
            } else {
                FirstRunSetup(
                    model: model,
                    microphone: microphone,
                    refresh: refreshPermissions)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { refreshPermissions() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshPermissions()
        }
    }

    private var appShell: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 9) {
                    A1Logo(size: 28)
                    Text("A1 Voice").font(.system(size: 16, weight: .semibold))
                }.padding(.horizontal, 18).padding(.top, 22)

                VStack(spacing: 3) {
                    ForEach(Page.allCases.filter { $0 != .settings }) { item in
                        SidebarButton(page: item, selection: Binding(get: { page }, set: { page = $0 }))
                    }
                    Spacer()
                    SidebarButton(page: .settings, selection: Binding(get: { page }, set: { page = $0 }))
                }
            }
            .padding(.bottom, 14)
            .frame(width: 212)
            .background(A1Brand.sidebar)

            Group {
                switch page {
                case .home: HomePage(model: model, showShortcuts: { page = .shortcuts })
                case .vocabulary: VocabularyPage(model: model)
                case .style: StylePage(model: model)
                case .shortcuts: ShortcutsPage(model: model)
                case .packs: VoicePacksPage(model: model)
                case .settings: PreferencesPage(model: model, refreshPermissions: refreshPermissions)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .task(id: model.canInsert) {
            while !model.canInsert && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                model.refreshInsertionAccess()
            }
        }
        .sheet(isPresented: $model.showingRecovery) {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("Recovery").font(.title2.bold())
                    Spacer()
                    Button("Done") { model.showingRecovery = false }.keyboardShortcut(.cancelAction)
                }
                ScrollView {
                    VStack(spacing: 12) {
                        if model.pendingDraft == nil && model.recentUnverified == nil {
                            Text("Nothing to recover").foregroundStyle(.secondary)
                        }
                        if let draft = model.recentUnverified {
                            HStack(spacing: 12) {
                                Image(systemName: "doc.on.clipboard")
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(draft.destination).font(.headline)
                                    Text(draft.reason + " Available for two minutes.")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Copy") {
                                    if model.copy(draft.text) { model.dismissUnverified(draft.id) }
                                }
                                Button("Dismiss") { model.dismissUnverified(draft.id) }
                            }
                            .padding(14).background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 11))
                        }
                        ForEach(model.heldDrafts.items) { draft in
                            HeldDraftCard(model: model, draft: draft)
                        }
                    }
                }
            }.padding(22).frame(width: 540, height: 400)
        }
    }

    private func refreshPermissions() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        model.refreshInsertionAccess()
    }

    private struct SidebarButton: View {
        let page: Page
        @Binding var selection: Page

        var body: some View {
            Button { selection = page } label: {
                Label(page.rawValue, systemImage: page.icon)
                    .font(.system(size: 14, weight: selection == page ? .semibold : .regular))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 11).frame(height: 36)
                    .background(selection == page ? A1Brand.selected : .clear,
                                in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            .buttonStyle(.plain).padding(.horizontal, 12)
        }
    }
}

private struct HomePage: View {
    @ObservedObject var model: AppModel
    let showShortcuts: () -> Void
    @State private var query = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if model.canInsert && !model.recordingLocalDraft {
                    VoiceHero(model: model)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Dictate in A1").font(.title.bold())
                        Text("Record here, then copy your draft. Turn on Accessibility to type directly in other apps.")
                            .foregroundStyle(.secondary)
                        HStack {
                            Button(model.recordingLocalDraft ? "Finish draft" : "Record draft",
                                   action: model.toggleLocalDraft)
                                .buttonStyle(.borderedProminent)
                                .disabled(!model.recordingLocalDraft && model.state != .idle)
                            if !model.recordingLocalDraft {
                                Button("Enable text insertion…") { model.openPrivacySettings(.accessibility) }
                                Button("Check again", action: model.refreshInsertionAccess)
                            } else {
                                Button("Cancel", role: .cancel, action: model.cancelDictation)
                            }
                        }
                        Text("In Accessibility, enable A1 Voice. Already on? Remove the old entry with −, then use + to add A1 Voice from Applications.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                if model.installStep != nil || model.installIssue != nil {
                    DownloadControl(model: model)
                }
                HStack(spacing: 14) {
                    CompactPicker(title: "Language") {
                        Picker("Language", selection: $model.speechLanguage) {
                            ForEach(SpeechLanguagePreference.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    CompactPicker(title: "Microphone") {
                        Picker("Microphone", selection: $model.microphonePreference) {
                            Text("Automatic (\(AudioCapture.resolvedInputDeviceName(preferredUID: nil)))")
                                .tag("automatic")
                            ForEach(model.inputDevices) { Text($0.name).tag($0.id) }
                        }
                    }
                    CompactPicker(title: "Style") {
                        Picker("Style", selection: $model.selectedProfile) {
                            ForEach(WritingProfile.allCases) { Text($0.title).tag($0) }
                        }
                    }
                }

                if let issue = model.dictationHotKeyError {
                    HStack {
                        Label(issue, systemImage: "keyboard.badge.exclamationmark")
                            .font(.callout).foregroundStyle(.secondary)
                        Spacer()
                        Button("Choose another", action: showShortcuts)
                    }
                    .padding(14).background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 11))
                }

                if model.recentSuccessfulText != nil, !model.firstUseComplete {
                    HStack(spacing: 14) {
                        Image(systemName: "arrow.uturn.backward.circle").font(.title2)
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Confirm undo once").fontWeight(.semibold)
                            Text("Return to the destination and press Command–Z. The inserted sentence should disappear.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Undo worked", action: model.confirmFirstUseUndo)
                            .buttonStyle(.borderedProminent).tint(A1Brand.ink)
                    }
                    .padding(16).overlay(RoundedRectangle(cornerRadius: 14).stroke(A1Brand.hairline))
                }

                HistoryTable(model: model, query: $query)
            }
            .frame(maxWidth: 1000, alignment: .leading)
            .padding(.horizontal, 44).padding(.vertical, 28)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }
}

private struct VoiceHero: View {
    @ObservedObject var model: AppModel

    private var lead: String {
        switch model.state {
        case .listening: return "Listening"
        case .transcribing: return "Transcribing"
        case .cleaning: return "Polishing"
        case .editing: return "Rewriting"
        default: return model.hotKeyBehavior == .hold ? "Hold" : "Press"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 13) {
                Text(lead).font(.system(size: 38, weight: .semibold, design: .rounded))
                if !model.isListening && model.state != .transcribing && model.state != .cleaning {
                    ShortcutKeys(label: model.dictationShortcut.label, large: true)
                    Text(model.hotKeyBehavior == .hold ? "and talk" : "to dictate")
                        .font(.system(size: 38, weight: .semibold, design: .rounded))
                }
            }
            .foregroundStyle(.white)
            HStack(spacing: 12) {
                Button("Record a draft", action: model.toggleLocalDraft)
                    .disabled(model.state != .idle)
                Text("Use the shortcut in the app where you want to type.")
                    .font(.callout).foregroundStyle(.white.opacity(0.85))
            }

            VoiceWave(samples: model.meter.samples, active: model.isListening, count: 72)
                .frame(height: 104)
        }
        .padding(.horizontal, 36).padding(.top, 31).padding(.bottom, 22)
        .background(A1Brand.ink, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(lead), shortcut \(model.dictationShortcut.label)")
    }
}

private struct VoiceWave: View {
    let samples: [Float]
    let active: Bool
    let count: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                let sample = samples.isEmpty ? 0 : samples[index % samples.count]
                let pattern = abs(sin(Double(index) * 0.41 + 0.6) * cos(Double(index) * 0.17 + 0.2))
                Capsule()
                    .fill(active ? A1Brand.voiceColor(at: Double(index) / Double(max(1, count - 1))) : A1Brand.voiceAtRest)
                    .frame(width: 4, height: active ? max(5, CGFloat(sample) * 86 + CGFloat(pattern) * 18) : 4)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: sample)
            }
        }.frame(maxWidth: .infinity).accessibilityHidden(true)
    }
}

private struct CompactPicker<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            content().labelsHidden().frame(maxWidth: .infinity)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct HeldDraftCard: View {
    @ObservedObject var model: AppModel
    let draft: AppModel.PendingDraft
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(draft.outcome == .uncertain ? "Check " + draft.destination + " before copying" : draft.destination).font(.system(size: 17, weight: .semibold))
                Spacer()
                Text(draft.reason).font(.caption).foregroundStyle(.secondary)
            }
            TextEditor(text: Binding(
                get: { model.heldDrafts.items.first(where: { $0.id == draft.id })?.text ?? draft.text },
                set: { model.editHeldDraft(draft.id, text: $0) }))
                .font(.body).frame(minHeight: 78, maxHeight: 160)
                .accessibilityLabel("Edit held draft")
            HStack {
                Spacer()
                Button("Discard", role: .destructive) { model.discardHeldDraft(draft.id) }
                Button("Copy and dismiss") { model.copyHeldDraft(draft.id) }
                    .disabled(draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .buttonStyle(.borderedProminent).tint(A1Brand.ink)
            }
        }
        .padding(20).overlay(RoundedRectangle(cornerRadius: 14).stroke(A1Brand.hairline))
    }
}

private struct HistoryTable: View {
    @ObservedObject var model: AppModel
    @Binding var query: String

    private var filtered: [TranscriptRecord] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !needle.isEmpty else { return model.history }
        return model.history.filter { "\($0.text) \($0.application)".lowercased().contains(needle) }
    }

    private var groups: [(Date, [TranscriptRecord])] {
        let calendar = Calendar.current
        let values = Dictionary(grouping: filtered) { calendar.startOfDay(for: $0.createdAt) }
        return values.keys.sorted(by: >).map { ($0, values[$0] ?? []) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("History").font(.system(size: 17, weight: .semibold))
                Spacer()
                if model.historyEnabled {
                    TextField("Search", text: $query).textFieldStyle(.plain)
                        .padding(.horizontal, 11).frame(width: 230, height: 34)
                        .background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 9))
                }
            }.padding(.bottom, 6)

            if !model.historyEnabled {
                VStack(spacing: 14) {
                    Text("History is off").font(.title3.weight(.semibold))
                    Text("Turn it on to keep your last 50 dictations, encrypted on this Mac.")
                        .foregroundStyle(.secondary)
                    Button("Turn on history") { model.historyEnabled = true }
                        .buttonStyle(.borderedProminent).tint(A1Brand.ink)
                }.frame(maxWidth: .infinity).padding(.vertical, 52).overlay(alignment: .top) { Divider() }
            } else if filtered.isEmpty {
                ContentUnavailableView(query.isEmpty ? "No dictations yet" : "No matches",
                                       systemImage: "waveform")
                    .frame(maxWidth: .infinity).padding(.vertical, 34)
            } else {
                ForEach(groups, id: \.0) { day, items in
                    Text(dayLabel(day)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .padding(.top, 6)
                    ForEach(items) { item in
                        HStack(spacing: 12) {
                            Text(item.createdAt, style: .time).font(.caption).foregroundStyle(.secondary)
                                .frame(width: 74, alignment: .leading)
                            Text(item.text).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                            Text(item.application).font(.caption).foregroundStyle(.secondary)
                            Button { model.copy(item.text) } label: { Image(systemName: "doc.on.doc") }
                                .buttonStyle(.borderless).accessibilityLabel("Copy dictation")
                        }.padding(.vertical, 9).overlay(alignment: .top) { Divider() }
                    }
                }
            }
        }.onAppear { model.loadHistoryIfNeeded() }
    }

    private func dayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInToday(date) { return "Today" }
        if Calendar.current.isDateInYesterday(date) { return "Yesterday" }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

private struct VocabularyPage: View {
    @ObservedObject var model: AppModel
    @State private var newTerm = ""

    private var terms: [String] {
        model.vocabularyText.split(whereSeparator: { $0 == "\n" || $0 == "," })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private var groups: [(String, [String])] {
        Dictionary(grouping: terms) { String($0.prefix(1)).uppercased() }
            .sorted { $0.key < $1.key }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageTitle("Vocabulary", detail: "Names, products and terms stay on this Mac.")
                HStack(spacing: 10) {
                    TextField("Name, product or term", text: $newTerm)
                        .textFieldStyle(.roundedBorder).onSubmit(add)
                    Button("Add", action: add).buttonStyle(.borderedProminent).tint(A1Brand.ink)
                        .disabled(newTerm.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if terms.isEmpty {
                    ContentUnavailableView("No custom words", systemImage: "text.book.closed",
                                           description: Text("Add a name or term A1 should preserve."))
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 34)], alignment: .leading, spacing: 18) {
                        ForEach(groups, id: \.0) { letter, values in
                            VStack(alignment: .leading, spacing: 0) {
                                ForEach(Array(values.enumerated()), id: \.element) { offset, term in
                                    HStack {
                                        Text(offset == 0 ? letter : "").font(.title3.weight(.semibold))
                                            .foregroundStyle(.secondary).frame(width: 28, alignment: .leading)
                                        Text(term)
                                        Spacer()
                                        Button { remove(term) } label: { Image(systemName: "xmark") }
                                            .buttonStyle(.borderless).foregroundStyle(.secondary)
                                            .accessibilityLabel("Remove \(term)")
                                    }.frame(height: 38).overlay(alignment: .top) { Divider() }
                                }
                            }
                        }
                    }
                }
            }.frame(maxWidth: 1000, alignment: .leading).padding(44)
        }
    }

    private func add() {
        let value = newTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty, !terms.contains(where: { $0.caseInsensitiveCompare(value) == .orderedSame }) else { return }
        model.vocabularyText = (terms + [value]).joined(separator: "\n")
        model.saveVocabulary(); newTerm = ""
    }

    private func remove(_ term: String) {
        model.vocabularyText = terms.filter { $0 != term }.joined(separator: "\n")
        model.saveVocabulary()
    }
}

private struct StylePage: View {
    @ObservedObject var model: AppModel
    private let details: [WritingProfile: String] = [
        .automatic: "Adapts to the app: email, messages, documents, or code", .email: "Mail, Outlook, Gmail",
        .message: "Messages, Slack, Discord, Teams", .notes: "Notes, Pages, Word, Notion, Docs",
        .code: "Xcode, VS Code, Cursor, and browser IDEs", .general: "Neutral formatting in every app"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageTitle("Style", detail: "Automatic follows the focused app. Choose another style to keep formatting fixed.")
                VStack(spacing: 0) {
                    ForEach(WritingProfile.allCases) { profile in
                        Button { model.selectedProfile = profile } label: {
                            HStack(spacing: 13) {
                                Image(systemName: model.selectedProfile == profile ? "circle.inset.filled" : "circle")
                                Text(profile.title).fontWeight(.semibold).frame(width: 100, alignment: .leading)
                                Text(details[profile] ?? "").foregroundStyle(.secondary)
                                Spacer()
                            }.frame(height: 48).contentShape(Rectangle())
                        }.buttonStyle(.plain).overlay(alignment: .top) { Divider() }
                    }
                }
                SettingSection("English dictation") {
                    Toggle("Reduce hesitation sounds and repeated starts", isOn: $model.smoothRestarts)
                    Text("Removes common “uh” and “um” pauses and short restarts such as “I, I think”. Leaves Code style alone.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                SettingSection("Code dictation") {
                    Toggle("Format spoken code in editors", isOn: $model.codeTemplatesEnabled)
                    Picker("Language", selection: $model.codeLanguage) {
                        ForEach(SourceLanguage.allCases) { language in
                            Text(language.rawValue).tag(language)
                        }
                    }.disabled(!model.codeTemplatesEnabled)
                    Text("In a .py file, try “for x in range of y new line print x”. Say “new line” by itself for a line break. Use Automatic or Code style.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                HStack(alignment: .top, spacing: 28) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("You say").font(.caption).foregroundStyle(.secondary)
                        Text("um let’s meet at two, sorry, three and, uh, bring the draft")
                    }
                    VStack(alignment: .leading, spacing: 7) {
                        Text("A1 writes").font(.caption).foregroundStyle(.secondary)
                        Text("Let’s meet at three and bring the draft.").fontWeight(.semibold)
                    }
                }.padding(18).background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 14))
            }.frame(maxWidth: 900, alignment: .leading).padding(44)
        }
    }
}

private struct ShortcutsPage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                PageTitle("Shortcuts", detail: "Click the keys, then type any available combination.")
                ShortcutRow(title: "Dictate", issue: model.dictationHotKeyError) {
                    ShortcutRecorder(shortcut: $model.dictationShortcut).frame(width: 190)
                }
                HStack(spacing: 14) {
                    BehaviorChoice(title: "Hold to talk", bars: [10, 22, 30, 18, 26],
                                   selected: model.hotKeyBehavior == .hold) { model.hotKeyBehavior = .hold }
                    BehaviorChoice(title: "Press to start and stop", bars: [12, 19, 25, 20, 12],
                                   selected: model.hotKeyBehavior == .toggle) { model.hotKeyBehavior = .toggle }
                }
                if model.hotKeyBehavior == .hold {
                    Label(
                        "Double-tap \(model.dictationShortcut.label) for hands-free dictation. Automatic uses the active app's Email, Message, Notes, Code, or Plain text style.",
                        systemImage: "hand.tap")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                }
                Divider()
                ShortcutRow(title: "Edit selected text", subtitle: "Say “all caps” or “lowercase”. Free-form edits need Creator.", issue: model.editingHotKeyError) {
                    ShortcutRecorder(shortcut: $model.editingShortcut).frame(width: 190)
                }
            }.frame(maxWidth: 900, alignment: .leading).padding(44)
        }
    }
}

private struct ShortcutRow<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    let issue: String?
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
                Spacer(); content()
            }
            if let issue { Label(issue, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.secondary) }
        }
    }
}

private struct BehaviorChoice: View {
    let title: String
    let bars: [CGFloat]
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .center, spacing: 4) {
                    ForEach(Array(bars.enumerated()), id: \.offset) { _, value in
                        Capsule().fill(Color.primary).frame(width: 3, height: value)
                    }
                    Spacer()
                }
                Text(title).fontWeight(.semibold)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
                .background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 11))
                .overlay(RoundedRectangle(cornerRadius: 11).stroke(selected ? Color.primary : A1Brand.hairline,
                                                                  lineWidth: selected ? 2 : 1))
        }.buttonStyle(.plain)
    }
}

private struct DownloadControl: View {
    @ObservedObject var model: AppModel
    @State private var delayed = false
    private var progressDetail: String {
        switch model.speechProgress {
        case .transfer(let value) where value <= 0: return "Connecting · About 600 MB"
        case .transfer, .preparing: return "Preparing speech recognition on this Mac…"
        case nil: return "Installing on this Mac…"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.restoringPacks {
                ProgressView("Checking this Mac…")
            } else if let stage = model.installStep {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(stage).font(.headline)
                        Spacer()
                        if case .transfer(let value) = model.speechProgress, value > 0, value < 1 {
                            Text(value, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                                .monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    if case .transfer(let value) = model.speechProgress, value > 0, value < 1 {
                        ProgressView(value: value).progressViewStyle(.linear)
                            .accessibilityLabel("Speech pack download")
                        Text("Downloading · About 600 MB").font(.callout).foregroundStyle(.secondary)
                    } else {
                        ProgressView().progressViewStyle(.linear).accessibilityLabel(stage)
                        Text(progressDetail).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(16).background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 12))
                .task(id: stage + String(describing: model.speechProgress)) {
                    delayed = false
                    do { try await Task.sleep(for: .seconds(45)) } catch { return }
                    delayed = true
                }
                if delayed {
                    Text("Still waiting for this step. Check your connection. If progress stays here, quit and reopen A1, then choose Speech only to retry.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if model.corePack == .ready {
                    Text("You can dictate while the rest downloads.").font(.caption)
                }
            } else if model.suiteInstalled {
                Label("A1 Voice installed", systemImage: "checkmark.circle").font(.headline)
            } else {
                if let issue = model.installIssue {
                    Text(issue).font(.caption).foregroundStyle(.secondary)
                        .lineLimit(3).help(issue)
                }
                Text("A1 Voice").font(.headline)
                Text("Dictation, English cleanup and voice editing. About 2.5 GB for all three local models.")
                    .font(.callout).foregroundStyle(.secondary)
                Button(model.corePack == .ready ? "Finish installing A1" : "Download A1 Voice",
                       action: model.installAll)
                    .buttonStyle(.borderedProminent).disabled(model.installationBusy)
                if model.corePack != .ready {
                    Button("Speech only · about 600 MB", action: model.installCorePack)
                        .buttonStyle(.link).disabled(model.installationBusy)
                }
            }
        }
    }
}

private struct VoicePacksPage: View {
    @ObservedObject var model: AppModel
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                PageTitle("Downloads", detail: "A1 works offline once installed.")
                DownloadControl(model: model)
                Group {
                    Text("Local models").font(.headline)
                    Text("Start with Basic Dictation for the lowest storage and processing needs. Cleanup adds an English model. Creator runs when you edit selected text.")
                        .font(.callout).foregroundStyle(.secondary)
                    VStack(alignment: .leading) {
                        PackLine(title: "Basic Dictation", detail: "Speech recognition in 25 languages",
                                 footnote: "Parakeet TDT v3 · CC-BY-4.0", size: "600 MB", dots: 24,
                                 state: model.corePack, action: model.installCorePack)
                        PackLine(title: "Cleanup Pack", detail: "Removes fillers and fixes punctuation in English",
                                 footnote: "Vedu Scribe 0.8B · Apache-2.0", size: "535 MB", dots: 21,
                                 state: model.cleanupPack, action: model.installCleanupPack)
                        PackLine(title: "Creator Pack", detail: "Edits selected text by voice",
                                 footnote: "Qwen 3.5 2B 4-bit · Apache-2.0", size: "1.4 GB", dots: 44,
                                 state: model.creatorPack, action: model.installCreatorPack)
                    }.disabled(model.installationBusy)
                }
            }.frame(maxWidth: 900, alignment: .leading).padding(44)
        }
    }
}

private struct PackLine: View {
    let title: String, detail: String, footnote: String, size: String
    let dots: Int
    let state: AppModel.PackState
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 17, weight: .semibold))
                    Text(detail).foregroundStyle(.secondary)
                }
                Spacer(); Text(size).font(.caption).foregroundStyle(.secondary)
                stateControl
            }
            HStack(spacing: 4) {
                ForEach(0..<dots, id: \.self) { index in
                    Circle().fill(A1Brand.voiceColor(at: Double(index) / Double(max(1, dots - 1)))).frame(width: 4, height: 4)
                }
            }
            Text(footnote).font(.caption2).foregroundStyle(.secondary)
            if case .failed(let message) = state { Text(message).font(.caption).foregroundStyle(A1Brand.coral).textSelection(.enabled) }
        }.padding(.vertical, 18).overlay(alignment: .top) { Divider() }
    }

    @ViewBuilder private var stateControl: some View {
        switch state {
        case .ready: Label("Ready", systemImage: "checkmark").font(.callout.weight(.semibold))
        case .installed: Label("Installed", systemImage: "checkmark")
        case .installing: ProgressView().controlSize(.small).padding(.horizontal, 12)
        case .notInstalled: Button("Download", action: action).buttonStyle(.borderedProminent).tint(A1Brand.ink)
        case .failed: Button("Retry", action: action)
        }
    }
}

private struct PreferencesPage: View {
    @ObservedObject var model: AppModel
    @State private var confirmClear = false
    let refreshPermissions: () -> Void
    @State private var microphone = AVCaptureDevice.authorizationStatus(for: .audio)
    @State private var accessibility = AXIsProcessTrusted()
    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Development"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                PageTitle("Settings", detail: "A1 stays local and under your control.")
                SettingSection("Floating control") {
                    Text("Auto keeps the controls away from your typing area when possible.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        ForEach(AppModel.OverlayPlacement.allCases) { placement in
                            Button { model.overlayPlacement = placement } label: {
                                VStack(spacing: 8) {
                                    RoundedRectangle(cornerRadius: 6).fill(A1Brand.fill).frame(height: 50)
                                        .overlay(alignment: placement == .auto ? .topTrailing : placement == .bottom ? .bottom : placement == .left ? .leading : .trailing) {
                                            Capsule().fill(A1Brand.ink).frame(width: 28, height: 6).padding(6)
                                        }
                                    Text(placement.title).font(.caption)
                                }.padding(8).frame(width: 112)
                                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(model.overlayPlacement == placement ? Color.primary : A1Brand.hairline,
                                                                                      lineWidth: model.overlayPlacement == placement ? 2 : 1))
                            }.buttonStyle(.plain)
                        }
                    }
                }
                SettingSection("Browser safety") {
                    Toggle("Confirm before inserting in browsers", isOn: $model.confirmBrowserInsertions)
                }
                SettingSection("History") {
                    Toggle("Save dictations on this Mac", isOn: $model.historyEnabled)
                    Text("A1 keeps up to 50 encrypted transcripts. Turning history off stops new saves and keeps earlier entries.")
                        .font(.caption).foregroundStyle(.secondary)
                    if let issue = model.historyError {
                        Label(issue, systemImage: "exclamationmark.triangle")
                    }
                    Button("Clear saved history…", role: .destructive) { confirmClear = true }
                        .confirmationDialog("Clear saved history on this Mac?", isPresented: $confirmClear,
                                            titleVisibility: .visible) {
                            Button("Clear saved history", role: .destructive, action: model.clearHistory)
                            Button("Cancel", role: .cancel) {}
                        } message: {
                            Text("This permanently removes saved entries in the current history database. Held drafts stay available.")
                        }
                }
                SettingSection("Permissions") {
                    PermissionLine(title: "Microphone", allowed: microphone == .authorized) {
                        model.openPrivacySettings(.microphone)
                    }
                    PermissionLine(title: "Accessibility", allowed: accessibility) {
                        model.openPrivacySettings(.accessibility)
                    }
                }
                SettingSection("About") {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("Version \(version)")
                            Text("GPL-3.0 or later").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Link("Source on GitHub", destination: URL(string: "https://github.com/fispiy/A1-Voice")!)
                    }
                }
            }.frame(maxWidth: 900, alignment: .leading).padding(44)
        }
        .onChange(of: model.canInsert) { _, allowed in accessibility = allowed }
        .onAppear { refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio)
        accessibility = AXIsProcessTrusted(); refreshPermissions()
    }
}

private struct SettingSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) { self.title = title; self.content = content }
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 17, weight: .semibold))
            content()
        }.padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
    }
}

private struct PermissionLine: View {
    let title: String, allowed: Bool
    let action: () -> Void
    var body: some View {
        HStack {
            Text(title); Spacer()
            Label(allowed ? "Allowed" : "Needed", systemImage: allowed ? "checkmark" : "exclamationmark.circle")
                .font(.caption).foregroundStyle(.secondary)
            Button("Open System Settings", action: action)
        }
    }
}

private struct FirstRunSetup: View {
    @ObservedObject var model: AppModel
    let microphone: AVAuthorizationStatus
    let refresh: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading) {
                VoiceWave(samples: Array(repeating: 0.45, count: 24), active: true, count: 44).frame(height: 150)
                Spacer()
                Text("Your voice.\nYour words.\nFree.")
                    .font(.system(size: 46, weight: .bold, design: .rounded)).foregroundStyle(.white)
                Spacer()
                HStack(spacing: 10) { A1Logo(size: 36); Text("A1 Voice").fontWeight(.semibold) }
                    .foregroundStyle(.white)
            }.padding(44).frame(width: 410).background(A1Brand.ink)

            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    Text("Set up A1 Voice").font(.system(size: 30, weight: .bold))
                    DownloadControl(model: model)
                    SetupStep(icon: "mic", title: "Microphone", detail: "To hear you while you dictate",
                              done: microphone == .authorized, disabled: model.corePack != .ready) {
                        if microphone == .notDetermined {
                            Task { @MainActor in _ = await AVCaptureDevice.requestAccess(for: .audio); refresh() }
                        } else { model.openPrivacySettings(.microphone) }
                    }
                    Text("Record in A1 without Accessibility. Enable it later to type in other apps.")
                        .font(.caption).foregroundStyle(.secondary)
                    Button("Check again", action: refresh).buttonStyle(.link)
                }.padding(36).frame(maxWidth: 650, alignment: .leading)
            }
        }
    }
}

private struct SetupStep: View {
    let icon, title, detail: String
    let done: Bool
    var disabled = false
    let action: () -> Void
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon).font(.title3).frame(width: 44, height: 44)
                .background(A1Brand.fill, in: RoundedRectangle(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if done { Image(systemName: "checkmark").font(.title3.weight(.bold)) }
            else { Button("Allow", action: action)
                    .buttonStyle(.borderedProminent).tint(A1Brand.ink).disabled(disabled) }
        }.padding(.vertical, 18).overlay(alignment: .top) { Divider() }
            .opacity(disabled ? 0.5 : 1)
    }
}

private struct PageTitle: View {
    let title, detail: String
    init(_ title: String, detail: String) { self.title = title; self.detail = detail }
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title).font(.system(size: 30, weight: .bold))
            Text(detail).foregroundStyle(.secondary)
        }
    }
}

private struct ShortcutKeys: View {
    let label: String
    var large = false
    var body: some View {
        HStack(spacing: 6) {
            ForEach(label.split(separator: " ").map(String.init), id: \.self) { key in
                Text(key).font(.system(size: large ? 17 : 13, weight: .semibold))
                    .padding(.horizontal, large ? 15 : 9).frame(height: large ? 52 : 32)
                    .background(Color(red: 52 / 255, green: 57 / 255, blue: 80 / 255),
                                in: RoundedRectangle(cornerRadius: large ? 12 : 8))
            }
        }
    }
}
