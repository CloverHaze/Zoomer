import CoreGraphics

enum WindowGeometry {
    static func flip(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x: rect.minX, y: primaryTop - rect.maxY, width: rect.width, height: rect.height)
    }

    static func zone(in bounds: CGRect, columns: Int, rows: Int, x: Int, y: Int) -> CGRect {
        let left = bounds.minX + (bounds.width * CGFloat(x) / CGFloat(columns)).rounded()
        let right = bounds.minX + (bounds.width * CGFloat(x + 1) / CGFloat(columns)).rounded()
        let top = bounds.minY + (bounds.height * CGFloat(y) / CGFloat(rows)).rounded()
        let bottom = bounds.minY + (bounds.height * CGFloat(y + 1) / CGFloat(rows)).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    static func resolve(_ region: CGRect, in bounds: CGRect) -> CGRect {
        let left = bounds.minX + (region.minX * bounds.width).rounded()
        let right = bounds.minX + (region.maxX * bounds.width).rounded()
        let top = bounds.minY + (region.minY * bounds.height).rounded()
        let bottom = bounds.minY + (region.maxY * bounds.height).rounded()
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    static func selection(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        let left = min(max(min(start.x, end.x), bounds.minX), bounds.maxX)
        let right = min(max(max(start.x, end.x), bounds.minX), bounds.maxX)
        let bottom = min(max(min(start.y, end.y), bounds.minY), bounds.maxY)
        let top = min(max(max(start.y, end.y), bounds.minY), bounds.maxY)
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }

    static func paletteFrame(size: CGSize, near button: CGRect, in bounds: CGRect) -> CGRect {
        let below = button.maxY + 1
        let above = button.minY - size.height - 1
        let y = below + size.height <= bounds.maxY ? below : (above >= bounds.minY ? above : below)
        return fit(CGRect(origin: CGPoint(x: button.minX - 8, y: y), size: size), in: bounds)
    }

    static func fit(_ frame: CGRect, in bounds: CGRect) -> CGRect {
        CGRect(
            x: min(max(frame.minX, bounds.minX), max(bounds.minX, bounds.maxX - frame.width)),
            y: min(max(frame.minY, bounds.minY), max(bounds.minY, bounds.maxY - frame.height)),
            width: frame.width,
            height: frame.height
        )
    }
}
