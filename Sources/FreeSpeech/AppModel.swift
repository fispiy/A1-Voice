import AppKit
import AVFoundation
import ApplicationServices

@MainActor
final class AppModel: ObservableObject {
    enum State: Equatable { case idle, listening, transcribing, cleaning, editing, reviewingEdit, success, error(String) }
    enum Mode { case dictation, edit }
    enum PackState: Equatable { case notInstalled, installing, ready, failed(String) }
    enum HotKeyBehavior: String, CaseIterable, Identifiable {
        case toggle, hold
        var id: String { rawValue }
        var title: String { self == .toggle ? "Press to start/stop" : "Hold to talk" }
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var liveTranscript = ""
    @Published private(set) var audioLevel: Float = 0
    @Published private(set) var history: [TranscriptRecord] = []
    @Published private(set) var corePack: PackState = .notInstalled
    @Published private(set) var cleanupPack: PackState = .notInstalled
    @Published private(set) var creatorPack: PackState = .notInstalled
    @Published private(set) var activeApplication = "No app selected"
    @Published private(set) var pendingDraft: String?
    @Published private(set) var lastRawTranscript = ""
    @Published private(set) var lastFinalTranscript = ""
    @Published private(set) var pendingEditOriginal: String?
    @Published private(set) var pendingEditReplacement: String?
    @Published private(set) var hotKeyRegistrationError: String?
    @Published private(set) var historyError: String?
    @Published var selectedProfile: WritingProfile = WritingProfile(
        rawValue: UserDefaults.standard.string(forKey: "selectedProfile") ?? "") ?? .automatic {
            didSet { UserDefaults.standard.set(selectedProfile.rawValue, forKey: "selectedProfile") }
        }
    @Published var vocabularyText = UserDefaults.standard.string(forKey: "vocabulary") ?? ""
    @Published var hotKeyBehavior: HotKeyBehavior = HotKeyBehavior(
        rawValue: UserDefaults.standard.string(forKey: "hotKeyBehavior") ?? "") ?? .toggle {
            didSet { UserDefaults.standard.set(hotKeyBehavior.rawValue, forKey: "hotKeyBehavior") }
        }
    @Published var historyEnabled: Bool = UserDefaults.standard.object(forKey: "historyEnabled") as? Bool ?? false {
        didSet { UserDefaults.standard.set(historyEnabled, forKey: "historyEnabled") }
    }

    weak var overlay: OverlayController?
    private let asr = LocalASREngine()
    private let cleanup = LocalCleanupEngine()
    private let writer = LocalWritingEngine()
    private let capture = AudioCapture()
    private let contextService = AppContextService()
    private let store = LocalHistoryStore()
    private var snapshot: AppContextSnapshot?
    private var mode: Mode = .dictation
    private var activeSessionID: UUID?
    private var holdSessionID: UUID?
    private var pipelineTask: Task<Void, Never>?
    private var dismissWorkItem: DispatchWorkItem?
    private var transitionOwner = DeferredStateOwner<State>()
    private var pendingEditSnapshot: AppContextSnapshot?

    init() {
        history = store.load()
        capture.onLevel = { [weak self] level in Task { @MainActor in self?.audioLevel = level } }
        if UserDefaults.standard.bool(forKey: "corePackInstalled") {
            Task { [weak self] in self?.installCorePack() }
        }
        if UserDefaults.standard.bool(forKey: "cleanupPackInstalled") {
            Task { [weak self] in self?.installCleanupPack() }
        }
        if UserDefaults.standard.bool(forKey: "creatorPackInstalled") {
            Task { [weak self] in self?.installCreatorPack() }
        }
    }

    var stateLabel: String {
        switch state {
        case .idle: return "Ready"
        case .listening: return mode == .edit ? "Say the edit" : "Listening"
        case .transcribing: return "Transcribing"
        case .cleaning: return "Polishing"
        case .editing: return "Rewriting"
        case .reviewingEdit: return "Review edit"
        case .success: return "Done"
        case .error(let message): return message
        }
    }

    var isListening: Bool { state == .listening }
    var resolvedProfile: WritingProfile {
        selectedProfile == .automatic ? (snapshot?.suggestedProfile ?? .general) : selectedProfile
    }

    func requestInitialPermissions() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    func installCorePack() {
        guard corePack != .installing else { return }
        corePack = .installing
        Task {
            do {
                // Recognition is the only hard dependency for dictation. Cleanup is optional
                // and falls back to deterministic rules when its model cannot load.
                try await asr.prepare()
                corePack = .ready
                UserDefaults.standard.set(true, forKey: "corePackInstalled")
            } catch { corePack = .failed(error.localizedDescription) }
        }
    }

    func installCleanupPack() {
        guard cleanupPack != .installing else { return }
        cleanupPack = .installing
        Task {
            do {
                try await cleanup.prepare()
                cleanupPack = .ready
                UserDefaults.standard.set(true, forKey: "cleanupPackInstalled")
            } catch {
                cleanupPack = .failed(error.localizedDescription)
            }
        }
    }

    func installCreatorPack() {
        guard creatorPack != .installing else { return }
        creatorPack = .installing
        Task {
            do {
                try await writer.prepare()
                creatorPack = .ready
                UserDefaults.standard.set(true, forKey: "creatorPackInstalled")
            }
            catch { creatorPack = .failed(error.localizedDescription) }
        }
    }

    func toggleDictation() { toggle(.dictation) }
    func toggleEditing() { toggle(.edit) }
    func dictationHotKeyPressed() {
        hotKeyBehavior == .hold ? beginHoldDictation() : toggleDictation()
    }
    func dictationHotKeyReleased() {
        guard hotKeyBehavior == .hold, holdSessionID == activeSessionID, isListening else { return }
        holdSessionID = nil
        stopDictation()
    }

    func toggle(_ requestedMode: Mode) {
        if isListening {
            guard requestedMode == mode else { return }
            stopDictation()
            return
        }
        guard state == .idle || isTerminalState else { return }
        start(requestedMode)
    }

    func stopDictation() {
        guard isListening, let id = activeSessionID, let originalSnapshot = snapshot else { return }
        let url: URL
        do { url = try capture.stop() }
        catch { fail(error.localizedDescription); return }
        let requestedMode = mode
        state = .transcribing
        pipelineTask = Task {
            do {
                let raw = try await asr.transcribe(url)
                try? FileManager.default.removeItem(at: url)
                guard !Task.isCancelled, activeSessionID == id else { return }
                lastRawTranscript = raw
                liveTranscript = raw
                let output: String
                if requestedMode == .edit {
                    state = .editing
                    output = try await writer.edit(
                        selection: originalSnapshot.selectedText,
                        instruction: raw,
                        profile: resolvedProfile)
                } else {
                    state = .cleaning
                    do {
                        output = try await cleanup.clean(raw, profile: resolvedProfile, vocabulary: vocabulary)
                    } catch {
                        guard !Task.isCancelled, activeSessionID == id else { return }
                        pendingDraft = raw
                        liveTranscript = raw
                        lastFinalTranscript = raw
                        activeSessionID = nil
                        fail("Cleanup failed; the complete raw draft was held")
                        return
                    }
                }
                guard !Task.isCancelled, activeSessionID == id else { return }
                finish(output, sessionID: id, snapshot: originalSnapshot, mode: requestedMode)
            } catch {
                try? FileManager.default.removeItem(at: url)
                guard !Task.isCancelled, activeSessionID == id else { return }
                fail(error.localizedDescription)
            }
            if activeSessionID == id { pipelineTask = nil }
        }
    }

    func cancelDictation() {
        cancelDelayedUI()
        pipelineTask?.cancel()
        pipelineTask = nil
        activeSessionID = nil
        holdSessionID = nil
        snapshot = nil
        clearPendingEdit()
        capture.cancel(); state = .idle; liveTranscript = ""; audioLevel = 0; overlay?.hide()
    }

    func approvePendingEdit() {
        guard state == .reviewingEdit, let replacement = pendingEditReplacement,
              let original = pendingEditSnapshot, let id = activeSessionID else { return }
        switch contextService.insert(replacement, into: original, editing: true) {
        case .held(let reason):
            pendingDraft = replacement
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit held: \(reason)")
        case .unsupported(let reason), .rejected(let reason):
            pendingDraft = replacement
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit not inserted: \(reason)")
        case .uncertain(let reason):
            pendingDraft = replacement
            clearPendingEdit()
            activeSessionID = nil
            fail("Edit outcome uncertain: \(reason)")
        case .inserted:
            clearPendingEdit()
            completeSuccess(replacement, sessionID: id)
        }
    }

    func cancelPendingEdit() {
        guard state == .reviewingEdit else { return }
        cancelDelayedUI()
        activeSessionID = nil
        clearPendingEdit()
        snapshot = nil
        state = .idle
        overlay?.hide()
    }

    func shutdown() { cancelDictation() }

    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    func copyPendingDraft() {
        guard let pendingDraft else { return }
        copy(pendingDraft)
        discardPendingDraft()
    }
    func discardPendingDraft() {
        pendingDraft = nil
        lastRawTranscript = ""
        lastFinalTranscript = ""
        snapshot = nil
    }
    func clearHistory() {
        if store.clear() {
            history = []
            historyError = nil
        } else {
            historyError = "A1 could not clear the encrypted history database."
        }
    }

    func reportHotKeyRegistration(dictationReady: Bool, editingReady: Bool) {
        if dictationReady && editingReady {
            hotKeyRegistrationError = nil
        } else {
            let unavailable = [
                dictationReady ? nil : "⌥ Space",
                editingReady ? nil : "⌘⌥ Space"
            ].compactMap { $0 }.joined(separator: " and ")
            hotKeyRegistrationError = "\(unavailable) could not be registered. Another app may already use it; menu controls remain available."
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
        return state == .success
    }

    private func start(_ requestedMode: Mode) {
        cancelDelayedUI()
        pipelineTask?.cancel()
        pipelineTask = nil
        guard pendingDraft == nil else { fail("Review or discard the pending draft first"); return }
        guard pendingEditReplacement == nil else { fail("Approve or cancel the pending edit first"); return }
        guard corePack == .ready else { fail("Install the Core Voice Pack"); return }
        guard requestedMode != .edit || creatorPack == .ready else { fail("Install the Creator Pack"); return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { fail("Allow Microphone access"); return }
        snapshot = contextService.capture()
        guard snapshot?.isSecure != true else { fail("A1 is disabled in secure fields"); return }
        guard snapshot?.isTerminal != true else { fail("Terminal dictation opens as a review draft"); return }
        guard snapshot?.isReadableTarget == true, let selectionRange = snapshot?.selectedRange else {
            fail("A1 could not verify this text field safely"); return
        }
        if requestedMode == .dictation, selectionRange.length > 0 {
            fail("Clear the selection before dictating"); return
        }
        if requestedMode == .edit, snapshot?.selectedText.isEmpty != false { fail("Select text to edit first"); return }
        mode = requestedMode
        activeSessionID = UUID()
        activeApplication = snapshot?.applicationName ?? "Unknown app"
        liveTranscript = ""; audioLevel = 0
        do { try capture.start(); state = .listening; overlay?.show() }
        catch { activeSessionID = nil; snapshot = nil; fail(error.localizedDescription) }
    }

    private func beginHoldDictation() {
        guard state == .idle || isTerminalState else { return }
        start(.dictation)
        holdSessionID = isListening ? activeSessionID : nil
    }

    private func finish(_ text: String, sessionID: UUID, snapshot: AppContextSnapshot, mode: Mode) {
        guard activeSessionID == sessionID else { return }
        let final = mode == .edit && resolvedProfile == .code
            ? text : text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else { fail("Nothing heard"); return }
        liveTranscript = final
        lastFinalTranscript = final
        if mode == .edit {
            pendingEditOriginal = snapshot.selectedText
            pendingEditReplacement = final
            pendingEditSnapshot = snapshot
            state = .reviewingEdit
            overlay?.show()
            return
        }
        switch contextService.insert(final, into: snapshot, editing: mode == .edit) {
        case .held(let reason):
            pendingDraft = final
            activeSessionID = nil
            fail("Draft held: \(reason)")
            return
        case .unsupported(let reason), .rejected(let reason):
            pendingDraft = final
            activeSessionID = nil
            fail("Draft not inserted: \(reason)")
            return
        case .uncertain(let reason):
            pendingDraft = final
            activeSessionID = nil
            fail("Insertion uncertain: \(reason)")
            return
        case .inserted:
            break
        }
        completeSuccess(final, sessionID: sessionID)
    }

    private func completeSuccess(_ final: String, sessionID: UUID) {
        if historyEnabled {
            let record = TranscriptRecord(text: final, createdAt: Date(), application: activeApplication, profile: resolvedProfile.rawValue)
            if store.save(record) {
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

    private func fail(_ message: String) {
        cancelDelayedUI()
        state = .error(message); overlay?.show()
        scheduleDismiss(after: 2.5, expected: .error(message), sessionID: activeSessionID)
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
