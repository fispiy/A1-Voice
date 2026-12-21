import AppKit
import AVFoundation
import ApplicationServices

@MainActor
final class AppModel: ObservableObject {
    enum State: Equatable { case idle, listening, transcribing, cleaning, editing, success, error(String) }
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
    @Published private(set) var creatorPack: PackState = .notInstalled
    @Published private(set) var activeApplication = "No app selected"
    @Published private(set) var pendingDraft: String?
    @Published private(set) var lastRawTranscript = ""
    @Published private(set) var lastFinalTranscript = ""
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

    init() {
        history = store.load()
        capture.onLevel = { [weak self] level in Task { @MainActor in self?.audioLevel = level } }
        if UserDefaults.standard.bool(forKey: "corePackInstalled") {
            Task { [weak self] in self?.installCorePack() }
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
                Task { try? await cleanup.prepare() }
            } catch { corePack = .failed(error.localizedDescription) }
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
        if hotKeyBehavior == .hold, isListening { stopDictation() }
    }

    func toggle(_ requestedMode: Mode) {
        if isListening { stopDictation(); return }
        guard state == .idle || isTerminalState else { return }
        start(requestedMode)
    }

    func stopDictation() {
        guard isListening, let id = activeSessionID, let url = capture.stop(),
              let originalSnapshot = snapshot else { return }
        let requestedMode = mode
        state = .transcribing
        Task {
            defer { try? FileManager.default.removeItem(at: url) }
            do {
                let raw = try await asr.transcribe(url)
                guard activeSessionID == id else { return }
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
                    output = try await cleanup.clean(raw, profile: resolvedProfile, vocabulary: vocabulary)
                }
                guard activeSessionID == id else { return }
                finish(output, sessionID: id, snapshot: originalSnapshot, mode: requestedMode)
            } catch {
                guard activeSessionID == id else { return }
                fail(error.localizedDescription)
            }
        }
    }

    func cancelDictation() {
        activeSessionID = nil
        capture.cancel(); state = .idle; liveTranscript = ""; overlay?.hide()
    }

    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
    func copyPendingDraft() {
        guard let pendingDraft else { return }
        copy(pendingDraft)
    }
    func discardPendingDraft() { pendingDraft = nil }
    func clearHistory() { store.clear(); history = [] }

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
        guard pendingDraft == nil else { fail("Review or discard the pending draft first"); return }
        guard corePack == .ready else { fail("Install the Core Voice Pack"); return }
        guard requestedMode != .edit || creatorPack == .ready else { fail("Install the Creator Pack"); return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { fail("Allow Microphone access"); return }
        snapshot = contextService.capture()
        guard snapshot?.isSecure != true else { fail("A1 is disabled in secure fields"); return }
        if requestedMode == .edit, snapshot?.selectedText.isEmpty != false { fail("Select text to edit first"); return }
        mode = requestedMode
        activeSessionID = UUID()
        activeApplication = snapshot?.applicationName ?? "Unknown app"
        liveTranscript = ""; audioLevel = 0
        do { try capture.start(); state = .listening; overlay?.show() }
        catch { fail(error.localizedDescription) }
    }

    private func beginHoldDictation() {
        guard state == .idle || isTerminalState else { return }
        start(.dictation)
    }

    private func finish(_ text: String, sessionID: UUID, snapshot: AppContextSnapshot, mode: Mode) {
        guard activeSessionID == sessionID else { return }
        let final = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !final.isEmpty else { fail("Nothing heard"); return }
        liveTranscript = final
        lastFinalTranscript = final
        switch contextService.insert(final, into: snapshot, editing: mode == .edit) {
        case .held(let reason):
            pendingDraft = final
            activeSessionID = nil
            fail("Draft held: \(reason)")
            return
        case .inserted:
            break
        }
        if historyEnabled {
            let record = TranscriptRecord(text: final, createdAt: Date(), application: activeApplication, profile: resolvedProfile.rawValue)
            store.save(record); history.insert(record, at: 0); history = Array(history.prefix(50))
        }
        state = .success
        overlay?.showSuccessThenHide()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in self?.state = .idle }
    }

    private func fail(_ message: String) {
        state = .error(message); overlay?.show()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in self?.state = .idle; self?.overlay?.hide() }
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
