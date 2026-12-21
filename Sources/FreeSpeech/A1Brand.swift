import AppKit
import SwiftUI

enum A1Brand {
    static let cobalt = Color(red: 0.18, green: 0.32, blue: 0.98)
    static let coral = Color(red: 1.00, green: 0.38, blue: 0.34)
    static let ink = Color(red: 0.07, green: 0.08, blue: 0.13)
    static let violet = Color(red: 0.48, green: 0.28, blue: 0.94)
    static let hairline = Color.primary.opacity(0.10)

    static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            NSColor.labelColor.setStroke()
            let path = NSBezierPath()
            path.lineWidth = 1.8
            path.lineCapStyle = .round
            path.move(to: .init(x: 3, y: 3)); path.line(to: .init(x: 8.5, y: 15)); path.line(to: .init(x: 12.2, y: 7))
            path.move(to: .init(x: 5.2, y: 8)); path.line(to: .init(x: 11.2, y: 8))
            path.move(to: .init(x: 14.5, y: 4)); path.line(to: .init(x: 14.5, y: 14))
            path.stroke()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "A1 Voice"
        return image
    }
}

struct A1Logo: View {
    var size: CGFloat = 40
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [A1Brand.cobalt, Color.purple, A1Brand.coral], startPoint: .topLeading, endPoint: .bottomTrailing))
            Canvas { context, canvas in
                var mark = Path()
                mark.move(to: CGPoint(x: canvas.width * 0.19, y: canvas.height * 0.76))
                mark.addLine(to: CGPoint(x: canvas.width * 0.42, y: canvas.height * 0.22))
                mark.addLine(to: CGPoint(x: canvas.width * 0.62, y: canvas.height * 0.68))
                mark.move(to: CGPoint(x: canvas.width * 0.27, y: canvas.height * 0.58))
                mark.addLine(to: CGPoint(x: canvas.width * 0.58, y: canvas.height * 0.58))
                mark.move(to: CGPoint(x: canvas.width * 0.67, y: canvas.height * 0.35))
                mark.addLine(to: CGPoint(x: canvas.width * 0.76, y: canvas.height * 0.26))
                mark.addLine(to: CGPoint(x: canvas.width * 0.76, y: canvas.height * 0.76))
                context.stroke(mark, with: .color(.white), style: StrokeStyle(lineWidth: max(2, size * 0.075), lineCap: .round, lineJoin: .round))
            }
            .padding(size * 0.08)
        }
        .frame(width: size, height: size)
        .shadow(color: A1Brand.cobalt.opacity(0.25), radius: size * 0.18, y: size * 0.08)
        .accessibilityLabel("A1 Voice logo")
    }
}
