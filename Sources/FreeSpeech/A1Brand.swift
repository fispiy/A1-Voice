import AppKit
import SwiftUI

enum A1Brand {
    static let cobalt = Color(red: 84 / 255, green: 113 / 255, blue: 1)
    static let coral = Color(red: 1, green: 97 / 255, blue: 87 / 255)
    static let ink = Color(red: 18 / 255, green: 20 / 255, blue: 31 / 255)
    static let violet = Color(red: 151 / 255, green: 84 / 255, blue: 240 / 255)
    static let voiceAtRest = Color(red: 86 / 255, green: 91 / 255, blue: 117 / 255)
    static let focus = Color(red: 108 / 255, green: 134 / 255, blue: 1)
    static let hairline = Color.primary.opacity(0.11)
    static let sidebar = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(red: 14 / 255, green: 16 / 255, blue: 24 / 255, alpha: 1)
            : NSColor(red: 242 / 255, green: 243 / 255, blue: 247 / 255, alpha: 1)
    })
    static let fill = Color.primary.opacity(0.065)
    static let selected = Color.primary.opacity(0.095)
    static let voiceGradient = LinearGradient(
        colors: [cobalt, violet, coral], startPoint: .leading, endPoint: .trailing)

    static func voiceColor(at fraction: Double) -> Color {
        let value = min(1, max(0, fraction))
        if value < 0.55 {
            return interpolate(cobaltRGB, violetRGB, value / 0.55)
        }
        return interpolate(violetRGB, coralRGB, (value - 0.55) / 0.45)
    }

    private static let cobaltRGB = (84.0, 113.0, 255.0)
    private static let violetRGB = (151.0, 84.0, 240.0)
    private static let coralRGB = (255.0, 97.0, 87.0)

    private static func interpolate(
        _ from: (Double, Double, Double), _ to: (Double, Double, Double), _ amount: Double
    ) -> Color {
        Color(
            red: (from.0 + (to.0 - from.0) * amount) / 255,
            green: (from.1 + (to.1 - from.1) * amount) / 255,
            blue: (from.2 + (to.2 - from.2) * amount) / 255)
    }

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
                .fill(LinearGradient(colors: [A1Brand.cobalt, A1Brand.violet, A1Brand.coral], startPoint: .topLeading, endPoint: .bottomTrailing))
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
        .accessibilityLabel("A1 Voice logo")
    }
}
