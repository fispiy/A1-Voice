import SwiftUI
import AppKit
import QuartzCore

enum OverlayLayout {
    static let recordingSize = NSSize(width: 220, height: 44)
    static let successSize = NSSize(width: 128, height: 44)
    static let statusSize = NSSize(width: 260, height: 48)

    static func errorText(_ message: String, draftIsSafe: Bool) -> String {
        draftIsSafe ? "Draft saved in A1" : message
    }
}

@MainActor
final class OverlayController: NSObject {
    private let window: NSPanel
    private let model: AppModel
    private var hideWorkItem: DispatchWorkItem?

    init(model: AppModel) {
        self.model = model
        window = NSPanel(
            contentRect: NSRect(origin: .zero, size: OverlayLayout.recordingSize),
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
        case .reviewingEdit: size = NSSize(width: 520, height: 430)
        case .reviewingInsertion: size = NSSize(width: 394, height: model.reviewHeight)
        case .error, .notice: size = OverlayLayout.statusSize
        case .success: size = OverlayLayout.successSize
        default: size = OverlayLayout.recordingSize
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
        let target = model.overlayTarget
        let reference = target.caret ?? target.field
        let screen = reference.flatMap { rect in
            NSScreen.screens.first { display in
                display.frame.contains(CGPoint(x: rect.midX, y: rect.midY))
            }
        } ?? NSScreen.main ?? NSScreen.screens.first
        guard let frame = screen?.visibleFrame else { return }
        let origin: NSPoint
        switch model.overlayPlacement {
        case .auto:
            origin = target.origin(in: frame, size: window.frame.size)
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
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                DestinationAppIcon(image: model.activeApplicationIcon,
                                   applicationName: model.activeApplication, size: 18)
                Text(model.activeApplication).font(.callout.weight(.semibold)).lineLimit(1)
                Spacer(minLength: 6)
                Text(model.reviewReason ?? "Confirm destination")
                    .lineLimit(1).layoutPriority(1)
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                Text(verbatim: model.codeReview
                    ? text.replacingOccurrences(of: "\n", with: "↵\n") : text)
                    .font(model.codeReview ? .system(.body, design: .monospaced) : .body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: 8) {
                if model.originalForReview != nil {
                    Button("Original", action: model.useOriginalForReview)
                }
                Button("Save", action: model.savePendingForLater)
                    .help("Keep in A1 until quit")
                Spacer(minLength: 4)
                Button("Cancel", role: .cancel, action: model.cancelPendingInsertion)
                if model.copyOnlyReview {
                    Button("Copy", action: model.copyPendingReview)
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Insert", action: model.approvePendingInsertion)
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.small)
        }
        .padding(13)
        .frame(width: 390, height: model.reviewHeight - 4)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(A1Brand.hairline))
    }

    @ViewBuilder private var compactCapsule: some View {
        if case .error(let message) = model.state {
            HStack(spacing: 10) {
                DestinationAppIcon(
                    image: model.activeApplicationIcon,
                    applicationName: model.activeApplication,
                    size: 26)
                Text(OverlayLayout.errorText(message, draftIsSafe: model.errorShowsDraftActions))
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                    .help(message)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .frame(width: OverlayLayout.statusSize.width, height: OverlayLayout.statusSize.height)
            .background(A1Brand.ink, in: Capsule())
            .accessibilityLabel(message)
        } else if case .notice(let message) = model.state {
            HStack(spacing: 10) {
                DestinationAppIcon(
                    image: model.activeApplicationIcon,
                    applicationName: model.activeApplication,
                size: 26)
                Text(message).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            }
            .foregroundStyle(.white).padding(.horizontal, 12)
            .frame(width: OverlayLayout.statusSize.width, height: OverlayLayout.statusSize.height)
            .background(A1Brand.ink, in: Capsule())
        } else {
            HStack(spacing: 12) {
                if model.state == .success {
                    DestinationAppIcon(
                        image: model.activeApplicationIcon,
                        applicationName: model.activeApplication,
                        size: 24)
                    Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
                    Text("Inserted").font(.system(size: 15, weight: .semibold))
                } else {
                    Button(action: model.cancelDictation) {
                        DestinationAppIcon(
                            image: model.activeApplicationIcon,
                            applicationName: model.activeApplication,
                            size: 28)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "xmark")
                                    .font(.system(size: 7, weight: .bold))
                                    .foregroundStyle(A1Brand.ink)
                                    .frame(width: 11, height: 11)
                                    .background(.white, in: Circle())
                            }
                    }
                    .accessibilityLabel("Cancel dictation")
                    .help("Cancel dictation")
                    if model.isListening {
                        VStack(alignment: .leading, spacing: 1) {
                            if model.isHandsFree {
                                Text("Hands-free").font(.system(size: 10, weight: .bold))
                            }
                            Text(model.activeStyleLabel)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.72))
                        }
                        LevelMeter(meter: model.meter).frame(maxWidth: .infinity, maxHeight: 30)
                        Button(action: model.stopDictation) {
                            Image(systemName: "checkmark").font(.system(size: 15, weight: .bold))
                                .foregroundStyle(A1Brand.ink).frame(width: 30, height: 30)
                                .background(Color.white, in: Circle())
                        }.accessibilityLabel("Finish dictation")
                    } else {
                        Text(model.stateLabel).font(.system(size: 15, weight: .semibold))
                        ProcessingDots().frame(maxWidth: .infinity)
                    }
                }
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white)
            .padding(.horizontal, model.state == .success ? 14 : 7)
            .frame(
                width: model.state == .success ? OverlayLayout.successSize.width : OverlayLayout.recordingSize.width,
                height: OverlayLayout.recordingSize.height)
            .background(A1Brand.ink, in: Capsule())
        }
    }

    private func editReview(original: String, replacement: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                DestinationAppIcon(
                    image: model.activeApplicationIcon,
                    applicationName: model.activeApplication,
                    size: 28)
                Text("Replace selected text?").font(.title3.weight(.semibold))
                Spacer()
                Text(model.activeApplication).font(.caption).foregroundStyle(.secondary)
            }
            reviewColumn("Original", text: original, comparedTo: replacement)
            Divider()
            reviewColumn("Replacement", text: replacement, comparedTo: original)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: model.cancelPendingEdit)
                Button("Replace", action: model.approvePendingEdit)
                    .buttonStyle(.borderedProminent).tint(A1Brand.ink)
            }
        }
        .padding(24).frame(width: 510, height: 420)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(A1Brand.hairline))
    }

    private func reviewColumn(_ title: String, text: String, comparedTo: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            ScrollView {
                Text(highlighted(text, comparedTo: comparedTo))
                    .font(.body)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxWidth: .infinity, minHeight: 80, maxHeight: 100)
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

private struct DestinationAppIcon: View {
    let image: NSImage?
    let applicationName: String
    let size: CGFloat

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "app.fill")
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.2)
                    .foregroundStyle(.secondary)
                    .background(Color.white.opacity(0.12))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 0.24, style: .continuous))
        .accessibilityLabel("\(applicationName) app")
    }
}

private struct LevelMeter: View {
    @ObservedObject var meter: AudioMeter
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<12, id: \.self) { index in
                let sample = meter.samples.indices.contains(index) ? meter.samples[index] : meter.level
                Capsule()
                    .fill(A1Brand.voiceColor(at: Double(index) / 11))
                    .frame(width: 3, height: max(4, CGFloat(sample) * 28))
                    .animation(reduceMotion ? nil : .linear(duration: 0.06), value: sample)
            }
        }
        .frame(maxHeight: .infinity)
        .accessibilityHidden(true)
    }
}

@MainActor
final class AudioMeter: ObservableObject {
    @Published private(set) var level: Float = 0
    @Published private(set) var samples: [Float] = Array(repeating: 0, count: 24)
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
                self.samples.removeFirst()
                self.samples.append(self.level)
            }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        sample.set(0)
        level = 0
        samples = Array(repeating: 0, count: 24)
    }
}

private struct ProcessingDots: View {
    @State private var phase = false
    var body: some View {
        HStack(spacing: 5) {
            ForEach(0..<8, id: \.self) { index in
                Capsule().fill(Color.white.opacity(0.55))
                    .frame(width: 3, height: 4)
                    .offset(y: phase ? (index.isMultiple(of: 2) ? -3 : 3) : 0)
                    .animation(.easeInOut(duration: 0.8).repeatForever().delay(Double(index) * 0.035), value: phase)
            }
        }.onAppear { phase = true }.accessibilityHidden(true)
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
