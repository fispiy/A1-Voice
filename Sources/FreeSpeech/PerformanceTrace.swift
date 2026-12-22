import Foundation
import os

/// Content-free local instrumentation for latency work in Instruments and Console.
/// Session identity is an in-memory signpost ID; dictated text, app names, selections,
/// audio, and destination identifiers are never included.
final class PipelineTrace: @unchecked Sendable {
    enum Event: String {
        case shortcutDown = "shortcut_down"
        case recordingReady = "recording_ready"
        case editingSelection = "editing_selection"
        case noSpeech = "no_speech"
        case release = "release"
        case fileClosed = "file_closed"
        case asrComplete = "asr_complete"
        case cleanupEntered = "cleanup_entered"
        case cleanupSkipped = "cleanup_skipped"
        case cleanupComplete = "cleanup_complete"
        case confirmationWait = "confirmation_wait"
        case targetValidationStarted = "target_validation_started"
        case pasteAttempted = "paste_attempted"
        case pasteUnverified = "paste_unverified"
        case accessibilityWriteAttempted = "ax_write_attempted"
        case accessibilityWriteVerified = "ax_write_verified"
        case draftPresented = "draft_presented"
        case cancelled = "cancelled"
        case failed = "failed"
    }

    private static let log = OSLog(subsystem: "org.fispiy.a1voice", category: "performance")
    private let signpostID = OSSignpostID(log: PipelineTrace.log)
    // Explicit local lab mode only. Emit to standard error, never to a network service.
    // Use a random ID per trace, independent of the user and the destination.
    private static let labEnabled = ProcessInfo.processInfo.environment["A1_LAB_TIMING"] == "1"
    private let labID = UUID().uuidString
    private let start = DispatchTime.now().uptimeNanoseconds

    func mark(_ event: Event) {
        let elapsedMilliseconds = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        if Self.labEnabled {
            let line = "A1LAB1,\(labID),\(event.rawValue),\(elapsedMilliseconds)\n"
            FileHandle.standardError.write(Data(line.utf8))
        }
        os_signpost(
            .event,
            log: Self.log,
            name: "DictationPipeline",
            signpostID: signpostID,
            "%{public}s %{public}llu",
            event.rawValue,
            elapsedMilliseconds)
    }
}
