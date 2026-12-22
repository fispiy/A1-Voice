import Foundation

/// Field-aware placement in AppKit coordinates. AX geometry is converted at capture time.
struct OverlayTarget {
    let field: CGRect?
    let caret: CGRect?

    static func convert(_ ax: CGRect?, primaryTop: CGFloat) -> CGRect? {
        guard let ax, ax.width >= 0, ax.height > 0, ax.width.isFinite,
              ax.height.isFinite, ax.minX.isFinite, ax.maxY.isFinite else { return nil }
        return CGRect(x: ax.minX, y: primaryTop - ax.maxY,
                      width: max(1, ax.width), height: ax.height)
    }

    func origin(in screen: CGRect, size: CGSize) -> CGPoint {
        let dx = max(0, min(18, (screen.width - size.width) / 2))
        let dy = max(0, min(18, (screen.height - size.height) / 2))
        let left = screen.minX + dx
        let right = max(left, screen.maxX - size.width - dx)
        let low = screen.minY + dy
        let high = max(low, screen.maxY - size.height - dy)
        let middle = (low + high) / 2
        let candidates = [CGPoint(x: right, y: high), CGPoint(x: left, y: high),
                          CGPoint(x: right, y: middle), CGPoint(x: left, y: middle),
                          CGPoint(x: right, y: low), CGPoint(x: left, y: low)]
        func score(_ point: CGPoint) -> CGFloat {
            let panel = CGRect(origin: point, size: size).insetBy(dx: -14, dy: -14)
            if let caret, panel.intersects(caret) { return .greatestFiniteMagnitude }
            guard let field else { return 0 }
            let overlap = panel.intersection(field)
            return overlap.isNull ? 0 : overlap.width * overlap.height
        }
        return candidates.min { score($0) < score($1) } ?? candidates[0]
    }
}
