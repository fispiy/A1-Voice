import SwiftUI
import AppKit

@MainActor
final class OverlayController: NSObject {
    private let window: NSPanel
    private let model: AppModel
    private var hideWorkItem: DispatchWorkItem?

    init(model: AppModel) {
        self.model = model
        window = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 92, height: 216),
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
        let size = model.state == .reviewingEdit || model.state == .reviewingInsertion
            ? NSSize(width: 520, height: 460) : NSSize(width: 92, height: 216)
        window.setContentSize(size)
        position()
        window.orderFrontRegardless()
    }

    func hide() {
        cancelScheduledHide()
        window.orderOut(nil)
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
        let origin = NSPoint(x: frame.maxX - window.frame.width - 18, y: frame.midY - window.frame.height / 2)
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

    private var compactCapsule: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(model.isListening ? A1Brand.cobalt : A1Brand.ink)
                    .frame(width: 56, height: 56)
                    .shadow(color: A1Brand.coral.opacity(model.isListening ? 0.42 : 0), radius: 14)
                Image(systemName: model.isListening ? "waveform" : statusIcon)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(.white)
                    .symbolEffect(.variableColor.iterative, isActive: model.isListening)
            }

            LevelMeter(level: model.audioLevel)
                .frame(width: 42, height: 58)

            Text(model.stateLabel)
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.88))
                .lineLimit(2)
                .multilineTextAlignment(.center)

            if model.state != .idle {
                HStack(spacing: 8) {
                    if model.isListening {
                        Button(action: model.stopDictation) {
                            Image(systemName: "checkmark")
                                .font(.system(size: 12, weight: .bold))
                                .frame(width: 30, height: 30)
                                .background(.white.opacity(0.13), in: Circle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.white)
                        .accessibilityLabel("Finish dictation")
                    }
                    Button(action: model.cancelDictation) {
                        Image(systemName: "xmark")
                            .font(.system(size: 11, weight: .bold))
                            .frame(width: 30, height: 30)
                            .background(.white.opacity(0.13), in: Circle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white)
                    .accessibilityLabel("Cancel dictation")
                }
            }
        }
        .padding(.vertical, 14)
        .frame(width: 84)
        .frame(minHeight: 190)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30).stroke(.white.opacity(0.16), lineWidth: 1))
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
        if model.state == .transcribing || model.state == .cleaning || model.state == .editing { return "ellipsis" }
        return "checkmark"
    }
}

private struct LevelMeter: View {
    let level: Float

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .fill(Color.white.opacity(0.82))
                    .frame(width: 4, height: max(7, CGFloat(level) * CGFloat([24, 42, 56, 38, 20][index])))
                    .animation(.spring(response: 0.14, dampingFraction: 0.72), value: level)
            }
        }
        .frame(maxHeight: .infinity)
    }
}
