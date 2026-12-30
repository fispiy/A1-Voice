import AppKit
import AVFoundation
import ApplicationServices

struct HandsFreeTapRecognizer {
    enum Action: Equatable { case begin, awaitSecondTap, enterHandsFree, finish, none }

    static let maximumTapDuration: TimeInterval = 0.30
    static let secondTapWindow: TimeInterval = 0.38
    private(set) var awaitingSecondTap = false

    mutating func pressed() -> Action {
        if awaitingSecondTap {
            awaitingSecondTap = false
            return .enterHandsFree
        }
        return .begin
    }

    mutating func released(after duration: TimeInterval) -> Action {
        guard duration <= Self.maximumTapDuration else {
            awaitingSecondTap = false
            return .finish
        }
        awaitingSecondTap = true
        return .awaitSecondTap
    }

    mutating func timeout() -> Action {
        guard awaitingSecondTap else { return .none }
        awaitingSecondTap = false
        return .finish
    }

    mutating func reset() { awaitingSecondTap = false }
}

@MainActor
final class AppModel: ObservableObject {
    enum State: Equatable { case idle, starting, preparingEditor, listening, transcribing, cleaning, editing, reviewingEdit, reviewingInsertion, success, notice(String), error(String) }
    enum Mode { case dictation, edit, localDraft }
    enum PackState: Equatable { case notInstalled, installed, installing, ready, failed(String) }
    struct PendingDraft: Identifiable {
        enum Outcome: String { case held, unsupported, rejected, uncertain, cleanupFailure }
        let id = UUID()
        var text: String
        let outcome: Outcome
        let reason: String
        let destination: String
        let createdAt: Date
        var title: String {
            outcome == .uncertain ? "Insertion unconfirmed — check the field before copying" : "Draft held for review"
        }
    }
    enum HotKeyBehavior: String, CaseIterable, Identifiable {
        case toggle, hold
        var id: String { rawValue }
        var title: String { self == .toggle ? "Press to start/stop" : "Hold to talk" }
    }
    enum OverlayPlacement: String, CaseIterable, Identifiable {
        case auto, bottom, left, right
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var liveTranscript = ""
    let meter = AudioMeter()
    @Published private(set) var history: [TranscriptRecord] = []
    @Published private(set) var corePack: PackState = .notInstalled
    @Published private(set) var cleanupPack: PackState = .notInstalled
    @Published private(set) var creatorPack: PackState = .notInstalled
    @Published private(set) var activeApplication = "No app selected"
    @Published private(set) var activeApplicationIcon: NSImage?
    @Published private(set) var heldDrafts = DraftShelf<PendingDraft>()
    var pendingDraft: PendingDraft? { heldDrafts.items.first }
    @Published private(set) var recentUnverified: PendingDraft?
    private var unverifiedExpiry: DispatchWorkItem?
    @Published private(set) var recentSuccessfulText: String?
    @Published private(set) var lastRawTranscript = ""
    @Published private(set) var lastFinalTranscript = ""
    @Published private(set) var pendingEditOriginal: String?
    @Published private(set) var pendingEditReplacement: String?
    @Published private(set) var pendingInsertionText: String?
    @Published private(set) var reviewReason: String?
    @Published private(set) var codeReview = false
    @Published private(set) var copyOnlyReview = false
    var reviewHeight: CGFloat {
        let text = pendingInsertionText ?? ""
        return text.count <= 54 && !text.contains("\n") ? 118 : 190
    }
    @Published private(set) var originalForReview: String?
    @Published private(set) var hotKeyRegistrationError: String?
    @Published private(set) var dictationHotKeyError: String?
    @Published private(set) var editingHotKeyError: String?
    @Published private(set) var historyError: String?
    @Published private(set) var errorShowsDraftActions = false
    @Published private(set) var detectedLanguageLabel = "Not detected"
    @Published private(set) var isHandsFree = false
    @Published private(set) var firstUseComplete = UserDefaults.standard.bool(forKey: "firstUseComplete")
    @Published var selectedProfile: WritingProfile = WritingProfile(
        rawValue: UserDefaults.standard.string(forKey: "selectedProfile") ?? "") ?? .automatic {
            didSet { UserDefaults.standard.set(selectedProfile.rawValue, forKey: "selectedProfile") }
        }
    @Published var codeLanguage = SourceLanguage(
        rawValue: UserDefaults.standard.string(forKey: "sourceLanguage") ?? "") ?? .automatic {
        didSet { UserDefaults.standard.set(codeLanguage.rawValue, forKey: "sourceLanguage") }
    }
    @Published var smoothRestarts = UserDefaults.standard.object(forKey: "smoothRestarts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(smoothRestarts, forKey: "smoothRestarts") }
    }
    @Published var codeTemplatesEnabled = UserDefaults.standard.object(forKey: "codeTemplates") as? Bool ?? true {
        didSet { UserDefaults.standard.set(codeTemplatesEnabled, forKey: "codeTemplates") }
    }

    @Published var vocabularyText = UserDefaults.standard.string(forKey: "vocabulary") ?? ""
    @Published var speechLanguage: SpeechLanguagePreference = SpeechLanguagePreference(
        rawValue: UserDefaults.standard.string(forKey: "speechLanguage") ?? "") ?? .automatic {
            didSet { UserDefaults.standard.set(speechLanguage.rawValue, forKey: "speechLanguage") }
        }
    @Published var microphonePreference: String = UserDefaults.standard.string(
        forKey: "microphonePreference") ?? "automatic" {
            didSet {
                UserDefaults.standard.set(microphonePreference, forKey: "microphonePreference")
                capture.setPreferredInputDevice(
                    uid: microphonePreference == "automatic" ? nil : microphonePreference)
            }
        }
    @Published var hotKeyBehavior: HotKeyBehavior = HotKeyBehavior(
        rawValue: UserDefaults.standard.string(forKey: "hotKeyBehavior") ?? "") ?? .hold {
            didSet {
                UserDefaults.standard.set(hotKeyBehavior.rawValue, forKey: "hotKeyBehavior")
                onShortcutChange?()
            }
        }
    @Published var dictationShortcut: HotKeyChoice = HotKeyChoice(
        rawValue: UserDefaults.standard.string(forKey: "dictationShortcut") ?? "") ?? .optionSpace {
            didSet {
                UserDefaults.standard.set(dictationShortcut.rawValue, forKey: "dictationShortcut")
                onShortcutChange?()
            }
        }
    @Published var editingShortcut: HotKeyChoice = HotKeyChoice(
        rawValue: UserDefaults.standard.string(forKey: "editingShortcut") ?? "") ?? .controlOptionSpace {
            didSet {
                UserDefaults.standard.set(editingShortcut.rawValue, forKey: "editingShortcut")
                onShortcutChange?()
            }
        }
    @Published var historyEnabled: Bool = UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? false {
        didSet {
            UserDefaults.standard.set(historyEnabled, forKey: "historyEnabled")
            if historyEnabled { loadHistoryIfNeeded() }
        }
    }
    @Published var overlayPlacement: OverlayPlacement = OverlayPlacement(
        rawValue: UserDefaults.standard.string(forKey: "overlayPlacement") ?? "") ?? .auto {
            didSet {
                UserDefaults.standard.set(overlayPlacement.rawValue, forKey: "overlayPlacement")
                overlay?.reposition()
            }
        }
    @Published var confirmBrowserInsertions: Bool = UserDefaults.standard.bool(forKey: "confirmBrowserInsertions") {
        didSet { UserDefaults.standard.set(confirmBrowserInsertions, forKey: "confirmBrowserInsertions") }
    }

    weak var overlay: OverlayController?
    var onShortcutChange: (() -> Void)?
    @Published private(set) var canInsert = AXIsProcessTrusted()
    var recordingLocalDraft: Bool { isListening && mode == .localDraft }

    func refreshInsertionAccess() {
        let now = AXIsProcessTrusted()
        guard now != canInsert else { return }
        canInsert = now
        onShortcutChange?()
    }

    func toggleLocalDraft() {
        guard NSApp.isActive else { return }
        toggle(.localDraft)
    }

    private func saveLocalDraft(_ text: String, reason: String) {
        heldDrafts.hold(PendingDraft(text: text, outcome: .held, reason: reason,
            destination: "A1 Voice", createdAt: Date()))
        finishQuietly()
        showingRecovery = true
    }
    private let asr = LocalASREngine()
    private let cleanup = LocalCleanupEngine()
    private let writer = LocalWritingEngine()
    private let capture = AudioCapture()
    private let contextService = AppContextService()
    private var historyStore: LocalHistoryStore?
    private var historyLoaded = false
    private var snapshot: AppContextSnapshot?
    var overlayTarget: OverlayTarget {
        snapshot?.overlayTarget ?? OverlayTarget(field: nil, caret: nil)
    }
    private var mode: Mode = .dictation
    private var activeSessionID: UUID?
    private var holdSessionID: UUID?
    private var pipelineTask: Task<Void, Never>?
    private var cleanupPreparationTask: Task<Void, Never>?
    private var creatorPreparationTask: Task<Void, Never>?
    private var dismissWorkItem: DispatchWorkItem?
    private var transitionOwner = DeferredStateOwner<State>()
    private var pendingEditSnapshot: AppContextSnapshot?
    private var pendingInsertionSnapshot: AppContextSnapshot?
    private var recentSuccessWorkItem: DispatchWorkItem?
    private var performanceTrace: PipelineTrace?
    private var handsFreeRecognizer = HandsFreeTapRecognizer()
    private var shortcutPressedAt: TimeInterval?
    private var pendingTapRelease: DispatchWorkItem?

    init() {
        if !UserDefaults.standard.bool(forKey: "adoptedHoldToTalkDefaultV2") {
            hotKeyBehavior = .hold
            UserDefaults.standard.set(true, forKey: "adoptedHoldToTalkDefaultV2")
        }
        let audioMeter = meter
        capture.onLevel = { [weak audioMeter] level in audioMeter?.ingest(level) }
        capture.setPreferredInputDevice(
            uid: microphonePreference == "automatic" ? nil : microphonePreference)
        if historyEnabled { loadHistoryIfNeeded() }
        Task { [weak self] in await self?.reloadInstalledPacksFromDisk() }
    }

    var stateLabel: String {
        switch state {
        case .idle: return "Ready"
        case .starting: return "Starting"
        case .preparingEditor: return "Preparing editor"
        case .listening: return mode == .edit ? "Say the edit" : "Listening"
        case .transcribing: return "Transcribing"
        case .cleaning: return "Polishing"
        case .editing: return "Rewriting"
        case .reviewingEdit: return "Review edit"
        case .reviewingInsertion: return "Review destination"
        case .success: return "Done"
        case .notice(let message): return message
        case .error(let message): return message
        }
    }

    var inputDevices: [AudioInputDevice] { AudioCapture.inputDevices() }

    var resolvedInputDevice: AudioInputDevice? {
        AudioCapture.resolvedInputDevice(
            preferredUID: microphonePreference == "automatic" ? nil : microphonePreference)
    }

    var isListening: Bool { state == .listening }
    var resolvedProfile: WritingProfile {
        selectedProfile == .automatic ? (snapshot?.suggestedProfile ?? .general) : selectedProfile
    }
    var activeStyleLabel: String { resolvedProfile.title }


    enum Component: Int, CaseIterable {
        case speech, polish, editor
        var label: String {
            switch self {
            case .speech: return "Speech recognition"
            case .polish: return "English cleanup"
            case .editor: return "Voice editing"
            }
        }
        var flag: String {
            switch self {
            case .speech: return "corePackInstalled"
            case .polish: return "cleanupPackInstalled"
            case .editor: return "creatorPackInstalled"
            }
        }
    }

    @Published var showingRecovery = false
    @Published var showingPreferences = false
    @Published private(set) var speechProgress: SpeechInstallProgress?
    private var speechInstallID: UUID?
    @Published private(set) var installStep: String?
    @Published private(set) var restoringPacks = true
    @Published private(set) var installIssue: String?

    static func missingComponents(_ states: [PackState]) -> [Component] {
        Component.allCases.filter { component in
            guard states.indices.contains(component.rawValue) else { return true }
            switch states[component.rawValue] {
            case .ready, .installed: return false
            case .installing, .notInstalled, .failed: return true
            }
        }
    }

    private var missing: [Component] { Self.missingComponents([corePack, cleanupPack, creatorPack]) }
    var suiteInstalled: Bool { !restoringPacks && missing.isEmpty }
    var installationBusy: Bool {
        restoringPacks || installStep != nil || [corePack, cleanupPack, creatorPack].contains(.installing)
    }

    func installAll() { install(missing) }
    func installCorePack() { install([.speech]) }
    func installCleanupPack() { install([.polish]) }
    func installCreatorPack() { install([.editor]) }

    private func setPack(_ component: Component, _ value: PackState) {
        switch component {
        case .speech: corePack = value
        case .polish: cleanupPack = value
        case .editor: creatorPack = value
        }
    }

    // Only an explicit button action may initiate a download. Preserve completed
    // stages on failure. A fresh process never resumes network traffic by itself.
    private func install(_ requested: [Component]) {
        guard !installationBusy, !requested.isEmpty else { return }
        installStep = "Preparing…"
        installIssue = nil
        Task { @MainActor in
            defer { installStep = nil }
            for (index, component) in requested.enumerated() {
                guard missing.contains(component) else { continue }
                installStep = "\(component.label) · \(index + 1) of \(requested.count)"
                setPack(component, .installing)
                do {
                    switch component {
                    case .speech:
                        let id = UUID()
                        speechInstallID = id
                        speechProgress = .transfer(0)
                        defer { speechInstallID = nil; speechProgress = nil }
                        try await asr.prepare { [weak self] update in
                            Task { @MainActor [weak self] in
                                guard let self, self.speechInstallID == id,
                                      let current = self.speechProgress else { return }
                                let next = current.advancing(to: update)
                                if current != next { self.speechProgress = next }
                            }
                        }
                    case .polish: try await cleanup.prepare()
                    case .editor: try await writer.prepare()
                    }
                    UserDefaults.standard.set(true, forKey: component.flag)
                    setPack(component, .ready)
                } catch {
                    setPack(component, .failed(error.localizedDescription))
                    installIssue = component.label + " could not be installed. " + error.localizedDescription
                    return
                }
            }
        }
    }

    private func reloadInstalledPacksFromDisk() async {
        defer { restoringPacks = false }
        let defaults = UserDefaults.standard
        if defaults.bool(forKey: Component.polish.flag) {
            if await LocalCleanupEngine.hasInstalledFiles() {
                cleanupPack = .installed
            } else {
                cleanupPack = .failed("English cleanup files are missing. Download this component again.")
                defaults.set(false, forKey: Component.polish.flag)
            }
        }
        if defaults.bool(forKey: Component.editor.flag) {
            if await LocalWritingEngine.hasInstalledFiles() {
                creatorPack = .installed
            } else {
                creatorPack = .failed("Voice editing files are missing. Download this component again.")
                defaults.set(false, forKey: Component.editor.flag)
            }
        }
        if defaults.bool(forKey: Component.speech.flag) {
            corePack = .installing
            do {
                try await asr.prepare(allowDownload: false)
                corePack = .ready
            } catch {
                let message = "Could not open speech recognition offline. " + error.localizedDescription
                corePack = .failed(message)
                installIssue = message
            }
        }
    }

    func toggleDictation() { toggle(.dictation) }
    func toggleEditing() { toggle(.edit) }
    func dictationHotKeyPressed() {
        guard hotKeyBehavior == .hold else { toggleDictation(); return }
        if isHandsFree, isListening {
            isHandsFree = false
            holdSessionID = nil
            stopDictation()
            return
        }
        switch handsFreeRecognizer.pressed() {
        case .enterHandsFree where isListening:
            pendingTapRelease?.cancel()
            pendingTapRelease = nil
            shortcutPressedAt = nil
            holdSessionID = nil
            isHandsFree = true
            overlay?.show()
        case .begin:
            shortcutPressedAt = ProcessInfo.processInfo.systemUptime
            beginHoldDictation()
        default:
            handsFreeRecognizer.reset()
        }
    }
    func dictationHotKeyReleased() {
        guard hotKeyBehavior == .hold, !isHandsFree,
              DeliverySafety.ownsRelease(hold: holdSessionID, active: activeSessionID),
              isListening else { return }
        let duration = max(0, ProcessInfo.processInfo.systemUptime - (shortcutPressedAt ?? 0))
        shortcutPressedAt = nil
        switch handsFreeRecognizer.released(after: duration) {
        case .awaitSecondTap:
            let sessionID = activeSessionID
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.pendingTapRelease = nil
                guard self.handsFreeRecognizer.timeout() == .finish,
                      DeliverySafety.ownsRelease(hold: self.holdSessionID, active: sessionID),
                      self.activeSessionID == sessionID, self.isListening else { return }
                self.holdSessionID = nil
                self.stopDictation()
            }
            pendingTapRelease?.cancel()
            pendingTapRelease = work
            DispatchQueue.main.asyncAfter(
                deadline: .now() + HandsFreeTapRecognizer.secondTapWindow, execute: work)
        case .finish:
            holdSessionID = nil
            stopDictation()
        default:
            break
        }
    }

    func toggle(_ requestedMode: Mode) {
        if isListening {
            guard requestedMode == mode else { return }
            stopDictation()
            return
        }
        guard state == .idle || isTerminalState else { return }
        if requestedMode == .edit, creatorPack == .installed {
            prepareCreatorAndStartEditing()
            return
        }
        start(requestedMode)
    }

    func stopDictation() {
        guard isListening, let id = activeSessionID else { return }
        let originalSnapshot = snapshot
        guard mode == .localDraft || originalSnapshot != nil else { cancelDictation(); return }
        pendingTapRelease?.cancel()
        pendingTapRelease = nil
        handsFreeRecognizer.reset()
        shortcutPressedAt = nil
        isHandsFree = false
        if mode != .localDraft { performanceTrace?.mark(.release) }
        let url: URL
        do { url = try capture.stop(); meter.stop() }
        catch { meter.stop(); fail(error.localizedDescription); return }
        performanceTrace?.mark(.fileClosed)
        let requestedMode = mode
        state = .transcribing
        pipelineTask = Task {
            do {
                let transcription = try await asr.transcribeDetailed(url, language: speechLanguage)
                let raw = transcription.text
                try? FileManager.default.removeItem(at: url)
                guard !Task.isCancelled, activeSessionID == id else { return }
                performanceTrace?.mark(.asrComplete)
                guard !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                    lastRawTranscript = ""
                    liveTranscript = ""
                    lastFinalTranscript = ""
                    dismissSilently()
                    return
                }
                detectedLanguageLabel = Self.languageLabel(for: transcription)
                lastRawTranscript = raw
                liveTranscript = raw
                // Claim a possible source session before attempting any grammar.
                // No failed code parse can reach normal prose delivery in this route.
                if requestedMode == .dictation, let originalSnapshot,
                   codeTemplatesEnabled, selectedProfile == .automatic || selectedProfile == .code,
                   originalSnapshot.potentialCodeTarget || selectedProfile == .code {
                    performanceTrace?.mark(.cleanupSkipped)
                    @MainActor func recover(_ reason: String) async {
                        if originalSnapshot.editorControl, originalSnapshot.canPreviewCode,
                           !(confirmBrowserInsertions && originalSnapshot.requiresExplicitInsertionReview) {
                            await self.finish(raw, sessionID: id, snapshot: originalSnapshot,
                                mode: .dictation, preserveCodeWhitespace: true, directVerifiedCode: true)
                            return
                        }
                        self.holdDraft(raw, outcome: .held, reason: reason, snapshot: originalSnapshot)
                        self.finishQuietly()
                    }
                    guard originalSnapshot.editorControl else {
                        await recover("Check editor focus")
                        return
                    }
                    guard transcription.requestedLanguage == .automatic || transcription.requestedLanguage == .english else {
                        await recover("English commands only")
                        return
                    }
                    guard originalSnapshot.editorLanguages.count <= 1,
                          codeLanguage == .automatic || originalSnapshot.editorLanguageHint == nil
                            || originalSnapshot.editorLanguageHint == codeLanguage else {
                        await recover("Conflicting languages")
                        return
                    }
                    let preference = codeLanguage == .automatic
                        ? (originalSnapshot.editorLanguageHint ?? .automatic) : codeLanguage
                    let snippet: String
                    let languageLabel: String
                    let needsReview: Bool
                    let inferredMap: Bool
                    if preference == .automatic,
                       SourceLanguage.isEditor(originalSnapshot.bundleIdentifier),
                       let literal = LiteralOutput.render(raw, title: originalSnapshot.windowTitle,
                                                          document: originalSnapshot.documentIdentifier) {
                        snippet = literal
                        languageLabel = literal.hasPrefix("puts(") ? "C" : "Java"
                        needsReview = false
                        inferredMap = false
                    } else {
                        guard let language = SourceLanguage.detect(
                            bundle: originalSnapshot.bundleIdentifier, document: originalSnapshot.documentIdentifier,
                            title: originalSnapshot.windowTitle, preference: preference, editorContext: true) else {
                            await recover("Check source language")
                            return
                        }
                        guard let proposal = language.proposal(raw, preceding: originalSnapshot.contextBefore) else {
                            await recover("Unclear code command")
                            return
                        }
                        // The old header renderer can propose invalid source fragments.
                        // Fail closed until these constructs have structured scope checks.
                        guard proposal.safeForEditor(language: language, preceding: originalSnapshot.contextBefore) else {
                            await recover("Check syntax or scope")
                            return
                        }
                        snippet = proposal.text
                        languageLabel = language.rawValue
                        needsReview = proposal.needsReview
                        inferredMap = proposal.kind == .inferredMap
                    }
                    lastFinalTranscript = snippet
                    liveTranscript = snippet
                    if !needsReview,
                       !(confirmBrowserInsertions && originalSnapshot.requiresExplicitInsertionReview),
                       CodeDeliveryPolicy.insertsDirectly(
                        grammarMatched: true,
                        canPreviewCode: originalSnapshot.canPreviewCode,
                        editorControl: originalSnapshot.editorControl) {
                        await finish(
                            snippet, sessionID: id, snapshot: originalSnapshot,
                            mode: .dictation, preserveCodeWhitespace: true,
                            directVerifiedCode: true)
                        return
                    }
                    codeReview = true
                    copyOnlyReview = !originalSnapshot.canPreviewCode || !originalSnapshot.editorControl
                    reviewReason = languageLabel + (copyOnlyReview ? " · Copy only"
                        : inferredMap ? " · Check pairs" : " · Review")
                    originalForReview = raw
                    pendingInsertionText = snippet
                    pendingInsertionSnapshot = originalSnapshot
                    state = .reviewingInsertion
                    performanceTrace?.mark(.confirmationWait)
                    overlay?.show()
                    return
                }
                let output: String
                if requestedMode == .edit {
                    guard let originalSnapshot else { dismissSilently(); return }
                    state = .editing
                    if transcription.allowsEnglishCleanup, resolvedProfile != .code,
                       let direct = DictationPolish.selectionEdit(originalSnapshot.selectedText, command: raw) {
                        output = direct
                    } else if creatorPack == .ready {
                        output = try await writer.edit(
                            selection: originalSnapshot.selectedText,
                            instruction: raw,
                            profile: resolvedProfile)
                    } else {
                        showNotice("Try All caps or add Creator")
                        return
                    }
                } else if resolvedProfile == .code {
                    performanceTrace?.mark(.cleanupSkipped)
                    output = raw
                } else {
                    do {
                        if transcription.allowsEnglishCleanup,
                           CleanupRouting.shouldRunModel(on: raw), cleanupPack == .ready {
                            state = .cleaning
                            performanceTrace?.mark(.cleanupEntered)
                            output = try await cleanup.clean(
                                raw, profile: resolvedProfile, vocabulary: vocabulary)
                            guard !Task.isCancelled, activeSessionID == id else { return }
                            performanceTrace?.mark(.cleanupComplete)
                        } else {
                            performanceTrace?.mark(.cleanupSkipped)
                            output = transcription.allowsEnglishCleanup
                                ? await cleanup.deterministicOnly(raw)
                                : raw
                        }
                    } catch {
                        guard !Task.isCancelled, activeSessionID == id else { return }
                        guard let originalSnapshot else {
                            saveLocalDraft(raw, reason: "Original words after cleanup failed")
                            return
                        }
                        holdDraft(
                            raw, outcome: .cleanupFailure,
                            reason: "Local cleanup failed; the complete raw transcript was preserved",
                            snapshot: originalSnapshot)
                        liveTranscript = raw
                        lastFinalTranscript = raw
                        activeSessionID = nil
                        fail("Cleanup failed; the complete raw draft was held", showsDraftActions: true)
                        return
                    }
                }
                guard !Task.isCancelled, activeSessionID == id else { return }
                let prose = smoothRestarts && requestedMode != .edit
                    ? SpeechRestarts.clean(
                        output, english: transcription.allowsEnglishCleanup,
                        profile: resolvedProfile)
                    : output
                if requestedMode == .localDraft {
                    let result = DictationPolish.polish(raw: raw, cleaned: prose,
                        english: transcription.allowsEnglishCleanup, profile: resolvedProfile)
                    saveLocalDraft(result.text, reason: result.needsReview
                        ? "Check the wording before copying" : "Edit here, then copy")
                    return
                }
                guard let originalSnapshot else { dismissSilently(); return }
                if requestedMode == .edit {
                    await finish(output, sessionID: id, snapshot: originalSnapshot, mode: requestedMode)
                } else {
                    let polished = DictationPolish.polish(raw: raw, cleaned: prose,
                        english: transcription.allowsEnglishCleanup, profile: resolvedProfile)
                    await finish(polished.text, sessionID: id, snapshot: originalSnapshot,
                                 mode: requestedMode, review: polished)
                }
            } catch {
                try? FileManager.default.removeItem(at: url)
                guard !Task.isCancelled, activeSessionID == id else { return }
                if let pipelineError = error as? A1PipelineError,
                   case .noSpeech = pipelineError {
                    dismissSilently()
                } else if let pipelineError = error as? A1PipelineError,
                          case .noAudio = pipelineError {
                    dismissSilently()
                } else {
                    fail(error.localizedDescription)
                }
            }
            if activeSessionID == id { pipelineTask = nil }
        }
    }

    func cancelDictation() {
        if activeSessionID != nil { performanceTrace?.mark(.cancelled) }
        cancelDelayedUI()
        pipelineTask?.cancel()
        pipelineTask = nil
        if DeliverySafety.canRetryEditor(
            cancelledDuringLoad: creatorPreparationTask != nil, state: creatorPack
        ) {
            creatorPack = .installed
        }
        creatorPreparationTask?.cancel()
        creatorPreparationTask = nil
        activeSessionID = nil
        holdSessionID = nil
        pendingTapRelease?.cancel()
        pendingTapRelease = nil
        handsFreeRecognizer.reset()
        shortcutPressedAt = nil
        isHandsFree = false
        snapshot = nil
        clearPendingEdit()
        clearPendingInsertion()
        lastRawTranscript = ""
        lastFinalTranscript = ""
        capture.cancel(); meter.stop(); state = .idle; liveTranscript = ""; overlay?.hide()
    }

    func approvePendingEdit() {
        Task { await approvePendingEditNow() }
    }

    private func approvePendingEditNow() async {
        guard state == .reviewingEdit, let replacement = pendingEditReplacement,
              let original = pendingEditSnapshot, let id = activeSessionID else { return }
        performanceTrace?.mark(.targetValidationStarted)
        let delivery = await contextService.insert(
            replacement, into: original, editing: true, trace: performanceTrace)
        guard activeSessionID == id else { return }
        switch delivery {
        case .held(let reason):
            holdDraft(replacement, outcome: .held, reason: reason, snapshot: original)
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit held: \(reason)", showsDraftActions: true)
        case .unsupported(let reason), .rejected(let reason):
            holdDraft(
                replacement, outcome: reason.contains("unsupported") ? .unsupported : .rejected,
                reason: reason, snapshot: original)
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit not inserted: \(reason)", showsDraftActions: true)
        case .uncertain(let reason):
            holdDraft(replacement, outcome: .uncertain, reason: reason, snapshot: original)
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit outcome uncertain: \(reason)", showsDraftActions: true)
        case .insertedUnverified:
            clearPendingEdit()
            markUnverified(replacement, destination: original.applicationName)
        case .inserted:
            performanceTrace?.mark(.accessibilityWriteVerified)
            clearPendingEdit()
            completeSuccess(replacement, sessionID: id)
        }
    }

    func cancelPendingEdit() {
        guard state == .reviewingEdit else { return }
        performanceTrace?.mark(.cancelled)
        cancelDelayedUI()
        activeSessionID = nil
        clearPendingEdit()
        snapshot = nil
        state = .idle
        overlay?.hide()
    }

    func useOriginalForReview() {
        guard state == .reviewingInsertion, let originalForReview else { return }
        pendingInsertionText = originalForReview
        self.originalForReview = nil
        codeReview = false
        reviewReason = copyOnlyReview ? "Original · Copy only" : "Original wording"
        overlay?.show()
    }

    func savePendingForLater() {
        guard state == .reviewingInsertion, let text = pendingInsertionText,
              let destination = pendingInsertionSnapshot else { return }
        holdDraft(text, outcome: .held, reason: "Saved for editing in A1", snapshot: destination)
        clearPendingInsertion()
        finishQuietly()
    }

    func approvePendingInsertion() {
        Task { await approvePendingInsertionNow() }
    }

    func copyPendingReview() {
        guard state == .reviewingInsertion, copyOnlyReview,
              let text = pendingInsertionText else { return }
        guard copy(text) else {
            reviewReason = "Copy failed · Try again"
            return
        }
        clearPendingInsertion()
        showNotice("Copied")
    }

    private func approvePendingInsertionNow() async {
        guard !copyOnlyReview else { return }
        guard state == .reviewingInsertion, let text = pendingInsertionText,
              let original = pendingInsertionSnapshot, let id = activeSessionID else { return }
        performanceTrace?.mark(.targetValidationStarted)
        let delivery = await contextService.insert(
            text, into: original, editing: false, trace: performanceTrace)
        guard activeSessionID == id else { return }
        switch delivery {
        case .held(let reason):
            holdDraft(text, outcome: .held, reason: reason, snapshot: original)
            clearPendingInsertion(); activeSessionID = nil
            fail("Draft held: \(reason)", showsDraftActions: true)
        case .unsupported(let reason):
            holdDraft(text, outcome: .unsupported, reason: reason, snapshot: original)
            clearPendingInsertion(); activeSessionID = nil
            fail("Draft not inserted: \(reason)", showsDraftActions: true)
        case .rejected(let reason):
            holdDraft(text, outcome: .rejected, reason: reason, snapshot: original)
            clearPendingInsertion(); activeSessionID = nil
            fail("Draft not inserted: \(reason)", showsDraftActions: true)
        case .uncertain(let reason):
            holdDraft(text, outcome: .uncertain, reason: reason, snapshot: original)
            clearPendingInsertion(); activeSessionID = nil
            fail("Insertion uncertain: \(reason)", showsDraftActions: true)
        case .inserted:
            performanceTrace?.mark(.accessibilityWriteVerified)
            clearPendingInsertion()
            completeSuccess(text, sessionID: id)
        case .insertedUnverified:
            clearPendingInsertion()
            markUnverified(text, destination: original.applicationName)
        }
    }

    func cancelPendingInsertion() {
        guard state == .reviewingInsertion else { return }
        performanceTrace?.mark(.cancelled)
        cancelDelayedUI()
        activeSessionID = nil
        clearPendingInsertion()
        snapshot = nil
        state = .idle
        overlay?.hide()
    }

    func shutdown() { cancelDictation() }

    @discardableResult
    func copy(_ text: String) -> Bool {
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.setString(text, forType: .string)
    }
    func copyPendingDraft() {
        guard let pendingDraft else { return }
        copyHeldDraft(pendingDraft.id)
    }
    func editHeldDraft(_ id: UUID, text: String) {
        heldDrafts.update(id) { $0.text = text }
    }
    func copyHeldDraft(_ id: UUID) {
        guard let draft = heldDrafts.items.first(where: { $0.id == id }) else { return }
        guard !draft.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if copy(draft.text) { discardHeldDraft(id) }
    }
    func discardPendingDraft() {
        if let id = pendingDraft?.id { discardHeldDraft(id) }
    }
    func discardHeldDraft(_ id: UUID) {
        let wasPresented = pendingDraft?.id == id
        heldDrafts.discard(id)
        // The snapshot and live transcript may already belong to a new recording.
        if wasPresented { errorShowsDraftActions = false }
    }
    func dismissUnverified(_ id: UUID) {
        guard recentUnverified?.id == id else { return }
        unverifiedExpiry?.cancel()
        unverifiedExpiry = nil
        recentUnverified = nil
    }
    func copyRecentSuccess() {
        guard let recentSuccessfulText else { return }
        _ = copy(recentSuccessfulText)
    }
    func confirmFirstUseUndo() {
        firstUseComplete = true
        UserDefaults.standard.set(true, forKey: "firstUseComplete")
    }
    func clearHistory() {
        if historyStore == nil && !LocalHistoryStore.hasSavedDatabase { return }
        loadHistoryIfNeeded()
        guard let historyStore else { return }
        if historyStore.clear() {
            history = []
            historyError = nil
        } else {
            historyError = "A1 could not clear the encrypted history database."
        }
    }

    func loadHistoryIfNeeded() {
        guard !historyLoaded else { return }
        let store = LocalHistoryStore()
        guard store.isAvailable else {
            historyError = "Saved history could not be opened safely. Your files have been preserved."
            return
        }
        historyStore = store
        historyError = nil
        history = store.load()
        historyLoaded = true
    }

    func reportHotKeyRegistration(dictationReady: Bool, editingReady: Bool) {
        let duplicate = dictationShortcut == editingShortcut
        dictationHotKeyError = dictationReady ? nil : duplicate
            ? "Choose a different shortcut for dictation."
            : "\(dictationShortcut.label) is unavailable. Dictation remains available from the menu bar."
        editingHotKeyError = editingReady ? nil : duplicate
            ? "Choose a different shortcut for editing."
            : "\(editingShortcut.label) is unavailable. Selection editing remains available from the menu bar."
        if dictationReady && editingReady {
            hotKeyRegistrationError = nil
        } else {
            hotKeyRegistrationError = [dictationHotKeyError, editingHotKeyError]
                .compactMap { $0 }.joined(separator: " ")
        }
    }

    func saveVocabulary() {
        UserDefaults.standard.set(vocabularyText, forKey: "vocabulary")
    }

    func openPrivacySettings(_ pane: PrivacyPane) {
        guard let url = URL(string: pane.url) else { return }
        NSWorkspace.shared.open(url)
    }

    private var vocabulary: [String] {
        vocabularyText.split(whereSeparator: { $0 == "\n" || $0 == "," }).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    private var isTerminalState: Bool {
        if case .error = state { return true }
        if case .notice = state { return true }
        return state == .success
    }

    private func start(_ intent: Mode) {
        // A click inside A1 cannot identify a previously focused external editor.
        let front = NSWorkspace.shared.frontmostApplication
        let ownApp = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            || (front?.bundleIdentifier != nil
                && front?.bundleIdentifier == Bundle.main.bundleIdentifier)
        if ownApp && intent == .edit {
            showNotice("Select text in another app")
            return
        }
        let requestedMode: Mode = ownApp && intent == .dictation ? .localDraft : intent
        performanceTrace = requestedMode == .localDraft ? nil : PipelineTrace()
        performanceTrace?.mark(.shortcutDown)
        cancelDelayedUI()
        pipelineTask?.cancel()
        pipelineTask = nil
        if heldDrafts.isFull && requestedMode != .dictation {
            showNotice("Open Recovery from the A1 menu")
            return
        }
        guard pendingEditReplacement == nil else { showNotice("Finish reviewing the edit first"); return }
        guard pendingInsertionText == nil else { showNotice("Finish reviewing the draft first"); return }
        guard corePack == .ready else { showNotice("Finish setup in A1 Voice"); return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { showNotice("Allow microphone access in A1 Voice"); return }
        if requestedMode == .edit { performanceTrace?.mark(.editingSelection) }
        mode = requestedMode
        state = .starting
        // Capture the destination before presenting any A1 window.
        if requestedMode == .localDraft {
            // No external destination exists for a manually started in-app draft.
            // A permission change during recording cannot upgrade this to auto-insert.
            snapshot = nil
            activeApplication = "A1 Voice"
            activeApplicationIcon = nil
        } else {
            refreshInsertionAccess()
            guard canInsert else { showNotice("Open A1 to record a draft"); return }
            let target = contextService.capture()
            guard target.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                  target.bundleIdentifier != Bundle.main.bundleIdentifier else {
                showNotice("Focus the destination first")
                return
            }
            snapshot = target
            activeApplication = snapshot?.applicationName ?? "Unknown app"
            activeApplicationIcon = snapshot?.applicationIcon
            guard snapshot?.isSecure != true else { showNotice("A1 is unavailable in secure fields"); return }
            guard snapshot?.isTerminal != true else { showNotice("A1 is unavailable in terminals"); return }
            guard snapshot?.isReadableTarget == true else {
                showNotice("Click a text field to dictate"); return
            }
            if requestedMode == .dictation,
               let selectionRange = snapshot?.selectedRange,
               selectionRange.length > 0 {
                showNotice("Clear the selection before dictating"); return
            }
            if requestedMode == .dictation,
               snapshot?.selectedRange == nil,
               snapshot?.allowsGuardedPaste != true {
                showNotice("This field does not support dictation"); return
            }
            if requestedMode == .edit, snapshot?.selectedRange == nil {
                showNotice("Select editable text first"); return
            }
            if requestedMode == .edit, snapshot?.selectedText.isEmpty != false { showNotice("Select text to edit first"); return }
        }
        if let oldNotice = recentUnverified?.id { dismissUnverified(oldNotice) }
        activeSessionID = UUID()
        overlay?.show()
        liveTranscript = ""; meter.stop()
        do {
            try capture.start()
            meter.start()
            state = .listening
            performanceTrace?.mark(.recordingReady)
            if requestedMode != .edit { prepareCleanupIfInstalled() }
            overlay?.show()
        } catch {
            activeSessionID = nil
            snapshot = nil
            fail(error.localizedDescription)
        }
    }

    private func prepareCleanupIfInstalled() {
        guard cleanupPack == .installed, cleanupPreparationTask == nil else { return }
        cleanupPack = .installing
        cleanupPreparationTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await cleanup.prepare(allowDownload: false)
                guard !Task.isCancelled else { return }
                cleanupPack = .ready
            } catch {
                guard !Task.isCancelled else { return }
                cleanupPack = .failed(
                    "Installed Cleanup Pack could not be loaded offline: \(error.localizedDescription)")
            }
            cleanupPreparationTask = nil
        }
    }

    private func prepareCreatorAndStartEditing() {
        cancelDelayedUI()
        creatorPreparationTask?.cancel()
        creatorPack = .installing
        state = .preparingEditor
        performanceTrace = PipelineTrace()
        performanceTrace?.mark(.shortcutDown)
        overlay?.show()
        creatorPreparationTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await writer.prepare(allowDownload: false)
                guard !Task.isCancelled else { return }
                creatorPack = .ready
                creatorPreparationTask = nil
                state = .idle
                start(.edit)
            } catch {
                guard !Task.isCancelled else { return }
                creatorPack = .failed(
                    "Installed Creator Pack could not be loaded offline: \(error.localizedDescription)")
                creatorPreparationTask = nil
                fail("The Creator Pack could not be prepared. Retry it in Voice packs.")
            }
        }
    }

    private func beginHoldDictation() {
        guard state == .idle || isTerminalState else { return }
        start(.dictation)
        holdSessionID = isListening ? activeSessionID : nil
    }

    private static func languageLabel(for result: ASRTranscription) -> String {
        guard let code = result.detectedLanguageCode else { return "Automatic · uncertain" }
        let name = Locale.current.localizedString(forLanguageCode: code)?.capitalized ?? code.uppercased()
        if let confidence = result.detectionConfidence, result.requestedLanguage == .automatic {
            return "\(name) · \(Int((confidence * 100).rounded()))% text confidence"
        }
        return name
    }

    private func finish(
        _ text: String, sessionID: UUID, snapshot: AppContextSnapshot,
        mode: Mode, review: DictationPolish.Result? = nil,
        preserveCodeWhitespace: Bool = false, directVerifiedCode: Bool = false
    ) async {
        guard activeSessionID == sessionID else { return }
        let final = preserveCodeWhitespace || (mode == .edit && resolvedProfile == .code)
            ? text : text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else { dismissSilently(); return }
        liveTranscript = final
        lastFinalTranscript = final
        if mode == .edit {
            pendingEditOriginal = snapshot.selectedText
            pendingEditReplacement = final
            pendingEditSnapshot = snapshot
            state = .reviewingEdit
            performanceTrace?.mark(.confirmationWait)
            overlay?.show()
            return
        }
        if !directVerifiedCode && ReviewDeliveryPolicy.requiresReview(
            contentNeedsReview: review?.needsReview == true,
            hasSelectionRange: snapshot.selectedRange != nil,
            allowsGuardedPaste: snapshot.allowsGuardedPaste,
            destinationRequiresReview: snapshot.requiresExplicitInsertionReview,
            confirmRiskyDestinations: confirmBrowserInsertions) {
            if review?.checkEnding == true {
                reviewReason = "Is the ending complete?"
            } else if review?.changedGrammar == true {
                reviewReason = "Review grammar"
            } else {
                reviewReason = nil
            }
            originalForReview = review?.needsReview == true && final != lastRawTranscript
                ? lastRawTranscript : nil
            copyOnlyReview = ReviewDeliveryPolicy.isCopyOnly(
                hasSelectionRange: snapshot.selectedRange != nil,
                allowsGuardedPaste: snapshot.allowsGuardedPaste)
            if copyOnlyReview { reviewReason = "Unverified field · Copy only" }
            pendingInsertionText = final
            pendingInsertionSnapshot = snapshot
            state = .reviewingInsertion
            performanceTrace?.mark(.confirmationWait)
            overlay?.show()
            return
        }
        performanceTrace?.mark(.targetValidationStarted)
        let delivery = await contextService.insert(
            final, into: snapshot, editing: mode == .edit, trace: performanceTrace)
        guard activeSessionID == sessionID else { return }
        switch delivery {
        case .held(let reason):
            holdDraft(final, outcome: .held, reason: reason, snapshot: snapshot)
            activeSessionID = nil
            fail("Draft held: \(reason)", showsDraftActions: true)
            return
        case .unsupported(let reason), .rejected(let reason):
            holdDraft(
                final, outcome: reason.contains("unsupported") ? .unsupported : .rejected,
                reason: reason, snapshot: snapshot)
            activeSessionID = nil
            fail("Draft not inserted: \(reason)", showsDraftActions: true)
            return
        case .uncertain(let reason):
            holdDraft(final, outcome: .uncertain, reason: reason, snapshot: snapshot)
            activeSessionID = nil
            fail("Insertion uncertain: \(reason)", showsDraftActions: true)
            return
        case .inserted:
            performanceTrace?.mark(.accessibilityWriteVerified)
        case .insertedUnverified:
            markUnverified(final, destination: snapshot.applicationName)
            return
        }
        completeSuccess(final, sessionID: sessionID)
    }

    /// The editor may have pasted successfully. Never retry or promise success.
    private func markUnverified(_ text: String, destination: String) {
        performanceTrace?.mark(.pasteUnverified)
        retainTemporary(PendingDraft(text: text, outcome: .uncertain,
            reason: "Check the field before copying.", destination: destination, createdAt: Date()))
        finishQuietly()
    }

    private func retainTemporary(_ item: PendingDraft) {
        unverifiedExpiry?.cancel()
        recentUnverified = item
        let id = item.id
        let expiry = DispatchWorkItem { [weak self] in self?.dismissUnverified(id) }
        unverifiedExpiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: expiry)
    }

    private func completeSuccess(_ final: String, sessionID: UUID) {
        recentSuccessWorkItem?.cancel()
        recentSuccessfulText = final
        let expiry = DispatchWorkItem { [weak self] in self?.recentSuccessfulText = nil }
        recentSuccessWorkItem = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + 120, execute: expiry)
        if historyEnabled {
            let record = TranscriptRecord(text: final, createdAt: Date(), application: activeApplication, profile: resolvedProfile.rawValue)
            loadHistoryIfNeeded()
            if historyStore?.save(record) == true {
                history.insert(record, at: 0)
                history = Array(history.prefix(50))
                historyError = nil
            } else {
                historyError = "A1 could not save this dictation to encrypted history."
            }
        }
        state = .success
        overlay?.showSuccessThenHide()
        scheduleDismiss(after: 0.9, expected: .success, sessionID: sessionID)
    }

    private func clearPendingEdit() {
        pendingEditOriginal = nil
        pendingEditReplacement = nil
        pendingEditSnapshot = nil
    }

    private func clearPendingInsertion() {
        codeReview = false
        copyOnlyReview = false
        reviewReason = nil
        originalForReview = nil
        pendingInsertionText = nil
        pendingInsertionSnapshot = nil
    }

    private func holdDraft(
        _ text: String, outcome: PendingDraft.Outcome, reason: String,
        snapshot: AppContextSnapshot
    ) {
        if heldDrafts.isFull {
            retainTemporary(PendingDraft(text: text, outcome: outcome, reason: reason,
                                         destination: snapshot.applicationName, createdAt: Date()))
            return
        }
        performanceTrace?.mark(.draftPresented)
        heldDrafts.hold(PendingDraft(
            text: text, outcome: outcome, reason: reason,
            destination: snapshot.applicationName, createdAt: Date()))
    }

    private func fail(_ message: String, showsDraftActions: Bool = false) {
        performanceTrace?.mark(.failed)
        if showsDraftActions { finishQuietly(); return }
        cancelDelayedUI()
        errorShowsDraftActions = showsDraftActions
        state = .error(message); overlay?.show()
        scheduleDismiss(
            after: showsDraftActions ? 1.25 : 2.5,
            expected: .error(message),
            sessionID: activeSessionID)
    }

    private func showNotice(_ message: String) {
        cancelDelayedUI()
        errorShowsDraftActions = false
        activeSessionID = nil
        holdSessionID = nil
        snapshot = nil
        state = .notice(message)
        overlay?.show()
        scheduleDismiss(after: 1.1, expected: .notice(message), sessionID: nil)
    }

    private func dismissSilently() {
        performanceTrace?.mark(.noSpeech)
        finishQuietly()
    }

    private func finishQuietly() {
        cancelDelayedUI()
        activeSessionID = nil
        holdSessionID = nil
        snapshot = nil
        pipelineTask = nil
        lastRawTranscript = ""
        lastFinalTranscript = ""
        liveTranscript = ""
        errorShowsDraftActions = false
        state = .idle
        overlay?.hide()
    }

    private func cancelDelayedUI() {
        transitionOwner.invalidate()
        dismissWorkItem?.cancel()
        dismissWorkItem = nil
        overlay?.cancelScheduledHide()
    }

    private func scheduleDismiss(after delay: TimeInterval, expected: State, sessionID: UUID?) {
        let token = transitionOwner.token(sessionID: sessionID, expectedState: expected)
        let work = DispatchWorkItem { [weak self] in
            guard let self,
                  self.transitionOwner.owns(
                    token, sessionID: self.activeSessionID, state: self.state) else { return }
            self.activeSessionID = nil
            self.snapshot = nil
            self.state = .idle
            self.overlay?.hide()
            self.dismissWorkItem = nil
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }
}

enum PrivacyPane {
    case microphone, accessibility
    var url: String {
        let root = "x-apple.systempreferences:com.apple.preference.security?Privacy_"
        switch self {
        case .microphone: return root + "Microphone"
        case .accessibility: return root + "Accessibility"
        }
    }
}
