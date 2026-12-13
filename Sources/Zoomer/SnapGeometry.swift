import Foundation

struct SnapDisplay: Equatable {
    let id: UInt32
    let frame: CGRect
    let visibleFrame: CGRect
}

struct SnapDropTarget: Equatable {
    let frame: CGRect
    let bounds: CGRect
}

enum SnapGeometry {
    static func zone(at point: CGPoint, on screen: CGRect, neighbors: [CGRect]) -> SnapZone? {
        let threshold: CGFloat = 8
        guard screen.insetBy(dx: -1, dy: -1).contains(point) else { return nil }
        let left = abs(point.x - screen.minX) <= threshold
        let right = abs(point.x - screen.maxX) <= threshold
        let top = abs(point.y - screen.minY) <= threshold
        let bottom = abs(point.y - screen.maxY) <= threshold
        guard left || right || top || bottom else { return nil }
        let reach = min(52, min(screen.width, screen.height) / 5)
        let nearLeft = point.x - screen.minX <= reach
        let nearRight = screen.maxX - point.x <= reach
        let nearTop = point.y - screen.minY <= reach
        let nearBottom = screen.maxY - point.y <= reach
        let y = min(max(point.y, screen.minY + 0.5), screen.maxY - 0.5)
        let x = min(max(point.x, screen.minX + 0.5), screen.maxX - 0.5)
        let sharesLeft = neighbors.contains { $0.contains(CGPoint(x: screen.minX - 0.5, y: y)) }
        let sharesRight = neighbors.contains { $0.contains(CGPoint(x: screen.maxX + 0.5, y: y)) }
        let sharesTop = neighbors.contains { $0.contains(CGPoint(x: x, y: screen.minY - 0.5)) }
        let sharesBottom = neighbors.contains { $0.contains(CGPoint(x: x, y: screen.maxY + 0.5)) }
        if nearTop, nearLeft { return sharesTop || sharesLeft ? nil : .topLeft }
        if nearTop, nearRight { return sharesTop || sharesRight ? nil : .topRight }
        if nearBottom, nearLeft { return sharesBottom || sharesLeft ? nil : .bottomLeft }
        if nearBottom, nearRight { return sharesBottom || sharesRight ? nil : .bottomRight }
        if left { return sharesLeft ? nil : .left }
        if right { return sharesRight ? nil : .right }
        if top { return sharesTop ? nil : .top }
        return sharesBottom ? nil : .bottom
    }

    static func target(for region: CGRect, in bounds: CGRect) -> SnapDropTarget {
        SnapDropTarget(frame: WindowGeometry.resolve(region, in: bounds), bounds: bounds)
    }

    static func dropTargets(for layout: SavedLayout, displays: [SnapDisplay],
                            preferred: SnapDisplay) -> [SnapDropTarget] {
        layout.activeWindows.compactMap {
            dropTarget(for: $0, adapting: layout.adaptToDisplays, displays: displays, preferred: preferred)
        }
    }

    static func dropTarget(for saved: SavedWindow, adapting: Bool, displays: [SnapDisplay],
                           preferred: SnapDisplay) -> SnapDropTarget? {
        let source = saved.displayFrame
        guard source.width > 0, source.height > 0, saved.frame.width > 0, saved.frame.height > 0 else { return nil }
        let bounds = (displays.first { $0.id == saved.displayID } ?? preferred).visibleFrame
        let offset = saved.frame.origin - source.origin
        let frame: CGRect
        if adapting {
            frame = WindowGeometry.resolve(CGRect(
                x: offset.x / source.width, y: offset.y / source.height,
                width: saved.frame.width / source.width, height: saved.frame.height / source.height
            ), in: bounds)
        } else {
            frame = CGRect(x: bounds.minX + offset.x, y: bounds.minY + offset.y,
                           width: saved.frame.width, height: saved.frame.height)
        }
        let size = CGSize(width: min(frame.width, bounds.width), height: min(frame.height, bounds.height))
        return SnapDropTarget(frame: WindowGeometry.fit(CGRect(origin: frame.origin, size: size), in: bounds),
                              bounds: bounds)
    }

    static func didResize(from first: CGRect, to second: CGRect) -> Bool {
        abs(first.width - second.width) > 3 || abs(first.height - second.height) > 3
    }

    static func didTranslate(from first: CGRect, to second: CGRect, along pointerOffset: CGPoint) -> Bool {
        let moved = second.origin - first.origin
        return hypot(moved.x, moved.y) >= 3 && moved.x * pointerOffset.x + moved.y * pointerOffset.y > 0
    }

    static func restoredFrame(_ previous: CGRect, from snapped: CGRect, start: CGPoint, pointer: CGPoint) -> CGRect {
        let ratio = min(max((start.x - snapped.minX) / snapped.width, 0), 1)
        let anchorY = min(max(start.y - snapped.minY, 0), 26)
        return CGRect(x: pointer.x - previous.width * ratio, y: pointer.y - anchorY,
                      width: previous.width, height: previous.height)
    }

    static func approximatelyEqual(_ first: CGRect, _ second: CGRect, tolerance: CGFloat = 3) -> Bool {
        abs(first.minX - second.minX) <= tolerance && abs(first.minY - second.minY) <= tolerance
            && abs(first.width - second.width) <= tolerance && abs(first.height - second.height) <= tolerance
    }
}

private extension CGPoint {
    static func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint {
        CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y)
    }
}
