import Foundation
import os

/// Content-free local instrumentation for latency work in Instruments and Console.
/// Session identity is an in-memory signpost ID; dictated text, app names, selections,
/// audio, and destination identifiers are never included.
final class PipelineTrace: @unchecked Sendable {
    enum Event: String {
        case shortcutDown = "shortcut_down"
        case recordingReady = "recording_ready"
        case release = "release"
        case fileClosed = "file_closed"
        case asrComplete = "asr_complete"
        case cleanupEntered = "cleanup_entered"
        case cleanupSkipped = "cleanup_skipped"
        case cleanupComplete = "cleanup_complete"
        case confirmationWait = "confirmation_wait"
        case targetValidationStarted = "target_validation_started"
        case accessibilityWriteAttempted = "ax_write_attempted"
        case accessibilityWriteVerified = "ax_write_verified"
        case draftPresented = "draft_presented"
        case cancelled = "cancelled"
        case failed = "failed"
    }

    private static let log = OSLog(subsystem: "org.fispiy.a1voice", category: "performance")
    private let signpostID = OSSignpostID(log: PipelineTrace.log)
    private let start = DispatchTime.now().uptimeNanoseconds

    func mark(_ event: Event) {
        let elapsedMilliseconds = (DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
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
