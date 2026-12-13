import CoreGraphics

enum WindowAnimation {
    static let duration = 0.15

    static func frame(from start: CGRect, to end: CGRect, progress rawProgress: Double) -> CGRect {
        let progress = min(max(rawProgress, 0), 1)
        let fraction = CGFloat(progress * progress * (3 - 2 * progress))
        func interpolate(_ start: CGFloat, _ end: CGFloat) -> CGFloat { start + (end - start) * fraction }
        return CGRect(x: interpolate(start.minX, end.minX), y: interpolate(start.minY, end.minY),
                      width: interpolate(start.width, end.width), height: interpolate(start.height, end.height))
    }
}
