import SwiftUI
import AppKit
import QuartzCore

@MainActor
final class OverlayController: NSObject {
    private let window: NSPanel
    private let model: AppModel
    private var hideWorkItem: DispatchWorkItem?

    init(model: AppModel) {
        self.model = model
        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 312, height: 66),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        super.init()
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.hidesOnDeactivate = false
        window.ignoresMouseEvents = false
        window.contentView = NSHostingView(rootView: VoiceCapsule(model: model))
    }

    func show() {
        cancelScheduledHide()
        let wasVisible = window.isVisible
        let size: NSSize
        switch model.state {
        case .reviewingEdit, .reviewingInsertion: size = NSSize(width: 520, height: 460)
        case .error: size = NSSize(width: 396, height: 128)
        default: size = NSSize(width: 312, height: 66)
        }
        window.setContentSize(size)
        position()
        let finalOrigin = window.frame.origin
        if !wasVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            window.alphaValue = 0
            window.setFrameOrigin(NSPoint(x: finalOrigin.x, y: finalOrigin.y - 6))
        }
        window.orderFrontRegardless()
        if !wasVisible && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.14
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().alphaValue = 1
                window.animator().setFrameOrigin(finalOrigin)
            }
        } else {
            window.alphaValue = 1
        }
    }

    func hide() {
        cancelScheduledHide()
        window.orderOut(nil)
    }

    func reposition() {
        guard window.isVisible else { return }
        position()
    }

    func showSuccessThenHide() {
        show()
        let work = DispatchWorkItem { [weak self] in
            self?.window.orderOut(nil)
            self?.hideWorkItem = nil
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65, execute: work)
    }

    func cancelScheduledHide() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
    }

    private func position() {
        let screen = NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let origin: NSPoint
        switch model.overlayPlacement {
        case .bottom:
            origin = NSPoint(
                x: frame.midX - window.frame.width / 2,
                y: frame.minY + 24)
        case .left:
            origin = NSPoint(
                x: frame.minX + 18,
                y: frame.midY - window.frame.height / 2)
        case .right:
            origin = NSPoint(
                x: frame.maxX - window.frame.width - 18,
                y: frame.midY - window.frame.height / 2)
        }
        window.setFrameOrigin(origin)
    }
}

struct VoiceCapsule: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if model.state == .reviewingEdit,
               let original = model.pendingEditOriginal,
               let replacement = model.pendingEditReplacement {
                editReview(original: original, replacement: replacement)
            } else if model.state == .reviewingInsertion,
                      let text = model.pendingInsertionText {
                insertionReview(text: text)
            } else {
                compactCapsule
            }
        }
    }

    private func insertionReview(text: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Confirm browser destination", systemImage: "safari")
                    .font(.headline)
                Spacer()
                Text(model.activeApplication).font(.caption).foregroundStyle(.secondary)
            }
            Text("A browser can reuse the same text field while switching tabs, pages, or conversations. Confirm that the intended destination is still visible before inserting.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                Text(text)
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 250, maxHeight: 250)
            .background(.black.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: model.cancelPendingInsertion)
                Button("Insert here", action: model.approvePendingInsertion)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 510, height: 450)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18)))
    }

    @ViewBuilder private var compactCapsule: some View {
        if case .error(let message) = model.state {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "exclamationmark.circle")
                    ScrollView { Text(message).frame(maxWidth: .infinity, alignment: .leading) }
                }
                if model.pendingDraft != nil {
                    HStack {
                        Spacer()
                        Button("Discard draft", role: .destructive, action: model.discardPendingDraft)
                        Button("Copy draft", action: model.copyPendingDraft)
                    }
                }
            }
            .padding(16)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        } else {
            HStack(spacing: 12) {
                if model.isListening {
                    LevelMeter(meter: model.meter).frame(width: 38, height: 32)
                } else {
                    Image(systemName: statusIcon).frame(width: 38)
                }
                Text(model.stateLabel).font(.headline)
                Spacer(minLength: 4)
                if model.isListening {
                    Button(action: model.stopDictation) {
                        Image(systemName: "stop.fill").frame(width: 32, height: 32)
                            .background(Color.white.opacity(0.16), in: Circle())
                    }.accessibilityLabel("Finish dictation")
                }
                if model.state != .success && model.state != .idle {
                    Button(action: model.cancelDictation) {
                        Image(systemName: "xmark").frame(width: 32, height: 32)
                    }.accessibilityLabel("Cancel dictation")
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 54)
            .background(A1Brand.ink, in: Capsule())
        }
    }

    private func editReview(original: String, replacement: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Review selected edit", systemImage: "text.badge.checkmark")
                    .font(.headline)
                Spacer()
                Text(model.activeApplication).font(.caption).foregroundStyle(.secondary)
            }
            HStack(alignment: .top, spacing: 12) {
                reviewColumn("Original", text: original, comparedTo: replacement)
                reviewColumn("Replacement", text: replacement, comparedTo: original)
            }
            Text("Changed words, names and numbers are highlighted. A1 will re-check the original field and selection only when you apply.")
                .font(.caption).foregroundStyle(.secondary)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: model.cancelPendingEdit)
                Button("Apply replacement", action: model.approvePendingEdit)
                    .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 510, height: 450)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(.white.opacity(0.18)))
    }

    private func reviewColumn(_ title: String, text: String, comparedTo: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                Text(highlighted(text, comparedTo: comparedTo))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10)
            .frame(maxWidth: .infinity, minHeight: 260, maxHeight: 260)
            .background(.black.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        }
    }

    private func highlighted(_ text: String, comparedTo: String) -> AttributedString {
        var result = AttributedString(text)
        let comparison = Set(comparedTo.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { $0.lowercased() })
        for word in text.split(whereSeparator: { !$0.isLetter && !$0.isNumber }) {
            guard !comparison.contains(word.lowercased()),
                  let attributedRange = result.range(of: String(word)) else { continue }
            result[attributedRange].backgroundColor = A1Brand.coral.opacity(0.28)
            result[attributedRange].foregroundColor = .primary
        }
        return result
    }

    private var statusIcon: String {
        if case .error = model.state { return "exclamationmark" }
        if model.state == .starting || model.state == .preparingEditor || model.state == .transcribing
            || model.state == .cleaning || model.state == .editing { return "ellipsis" }
        return "checkmark"
    }
}

private struct LevelMeter: View {
    @ObservedObject var meter: AudioMeter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var level: Float { min(1, max(0, meter.level)) }

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(0.82))
                    .frame(width: 4, height: max(7, CGFloat(level) * CGFloat([14, 24, 32, 22, 12][index])))
                    .animation(reduceMotion ? nil : .linear(duration: 0.06), value: level)
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

@MainActor
final class AudioMeter: ObservableObject {
    @Published private(set) var level: Float = 0
    nonisolated private let sample = MeterSample()
    private var timer: Timer?

    /// Called from the realtime audio callback. It performs one bounded lock and never
    /// creates a MainActor task or publishes a SwiftUI update from the audio thread.
    nonisolated func ingest(_ value: Float) {
        sample.set(min(1, max(0, value)))
    }

    func start() {
        stop()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.level = self.sample.get()
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sample.set(0)
        level = 0
    }
}

private final class MeterSample: @unchecked Sendable {
    private let lock = NSLock()
    private var value: Float = 0

    func set(_ newValue: Float) {
        lock.lock()
        value = newValue
        lock.unlock()
    }

    func get() -> Float {
        lock.lock()
        defer { lock.unlock() }
        return value
    }
}
