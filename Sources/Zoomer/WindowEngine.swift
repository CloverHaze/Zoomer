import AppKit
import ApplicationServices

struct WindowDisplay {
    let id: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect
}

enum WindowEngineError: LocalizedError {
    case permission, noWindow, fullScreen, noDisplay, noDisplayInDirection, refused, noHistory

    var errorDescription: String? {
        switch self {
        case .permission: return "Enable Accessibility in System Settings to arrange windows."
        case .noWindow: return "Select a window in another app and try again."
        case .fullScreen: return "Exit full screen before arranging this window."
        case .noDisplay: return "Zoomer couldn’t find a display for this window."
        case .noDisplayInDirection: return "There’s no display in the selected direction."
        case .refused: return "This window couldn’t be moved or resized as requested."
        case .noHistory: return "There’s no previous frame for this window."
        }
    }
}

@MainActor
final class WindowEngine {
    private struct History {
        var frames: [CGRect]
        var lastUsed: UInt64
    }

    private var history: [AXUIElement: History] = [:]
    private var revision: UInt64 = 0

    var displays: [WindowDisplay] {
        let screens = NSScreen.screens
        guard let primaryTop = screens.first?.frame.maxY else { return [] }
        return screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            return WindowDisplay(
                id: number.uint32Value,
                frame: WindowGeometry.flip(screen.frame, primaryTop: primaryTop),
                visibleFrame: WindowGeometry.flip(screen.visibleFrame, primaryTop: primaryTop)
            )
        }
    }

    func frontmostWindow(in application: NSRunningApplication? = nil) throws -> AXUIElement {
        try requireAccessibility()
        guard let app = application ?? NSWorkspace.shared.frontmostApplication,
              !app.isTerminated, app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            throw WindowEngineError.noWindow
        }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.35)
        guard let window = axElement(attribute(kAXFocusedWindowAttribute, of: element))
                ?? axElement(attribute(kAXMainWindowAttribute, of: element)) else {
            throw WindowEngineError.noWindow
        }
        return try eligibleWindow(window)
    }

    func windowUnderMouse() throws -> AXUIElement {
        try requireAccessibility()
        guard let mouse = CGEvent(source: nil)?.location else { throw WindowEngineError.noWindow }
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.35)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(mouse.x), Float(mouse.y), &hit) == .success,
              let element = hit else { throw WindowEngineError.noWindow }
        if let window = axElement(attribute(kAXWindowAttribute, of: element)) {
            return try eligibleWindow(window)
        }
        var ancestor: AXUIElement? = element
        for _ in 0..<20 {
            guard let current = ancestor else { break }
            if attribute(kAXRoleAttribute, of: current) as? String == kAXWindowRole {
                return try eligibleWindow(current)
            }
            ancestor = axElement(attribute(kAXParentAttribute, of: current))
        }
        throw WindowEngineError.noWindow
    }

    func frame(of window: AXUIElement) throws -> CGRect {
        guard let position = axValue(attribute(kAXPositionAttribute, of: window)),
              let size = axValue(attribute(kAXSizeAttribute, of: window)) else {
            throw WindowEngineError.noWindow
        }
        var origin = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(position, .cgPoint, &origin),
              AXValueGetValue(size, .cgSize, &dimensions),
              origin.x.isFinite, origin.y.isFinite, dimensions.width.isFinite, dimensions.height.isFinite,
              dimensions.width > 0, dimensions.height > 0 else { throw WindowEngineError.noWindow }
        return CGRect(origin: origin, size: dimensions)
    }

    func display(for frame: CGRect) throws -> WindowDisplay {
        let available = displays
        guard let nearest = available.min(by: {
            let leftArea = overlap(frame, $0.frame)
            let rightArea = overlap(frame, $1.frame)
            if leftArea != rightArea { return leftArea > rightArea }
            return distance(from: frame, to: $0.frame) < distance(from: frame, to: $1.frame)
        }) else { throw WindowEngineError.noDisplay }
        return nearest
    }

    func adjacentDisplay(to source: WindowDisplay, toward direction: DisplayDirection) throws -> WindowDisplay {
        let candidates = displays.filter { candidate in
            guard candidate.id != source.id else { return false }
            switch direction {
            case .left: return candidate.frame.midX < source.frame.midX
            case .right: return candidate.frame.midX > source.frame.midX
            case .above: return candidate.frame.midY < source.frame.midY
            case .below: return candidate.frame.midY > source.frame.midY
            }
        }
        func distanceToCenter(_ display: WindowDisplay) -> CGFloat {
            let dx = display.frame.midX - source.frame.midX
            let dy = display.frame.midY - source.frame.midY
            return dx * dx + dy * dy
        }
        guard let nearest = candidates.min(by: { distanceToCenter($0) < distanceToCenter($1) }) else {
            throw WindowEngineError.noDisplayInDirection
        }
        return nearest
    }

    func move(_ window: AXUIElement, to origin: CGPoint) throws {
        let current = try frame(of: window)
        try setFrame(CGRect(origin: origin, size: current.size), for: window)
    }

    func resize(_ window: AXUIElement, to size: CGSize) throws {
        let current = try frame(of: window)
        try setFrame(CGRect(origin: current.origin, size: size), for: window)
    }

    func setFrame(_ target: CGRect, for window: AXUIElement, inside bounds: CGRect? = nil) throws {
        let original = try frame(of: eligibleWindow(window))
        let result = try apply(target, to: window, from: original, inside: bounds)
        if result != original { remember(original, for: window) }
    }

    func revert(_ window: AXUIElement) throws {
        let original = try frame(of: eligibleWindow(window))
        guard var entry = history[window], let saved = entry.frames.last else {
            throw WindowEngineError.noHistory
        }
        let bounds = try display(for: saved).visibleFrame
        _ = try apply(WindowGeometry.fit(saved, in: bounds), to: window, from: original, inside: bounds)
        entry.frames.removeLast()
        history[window] = entry.frames.isEmpty ? nil : entry
    }

    private func apply(_ target: CGRect, to window: AXUIElement, from original: CGRect,
                       inside bounds: CGRect?) throws -> CGRect {
        guard target.width > 0, target.height > 0, target.width.isFinite, target.height.isFinite,
              target.origin.x.isFinite, target.origin.y.isFinite else { throw WindowEngineError.refused }
        if target == original { return original }
        // Some applications clamp size to their own limits. Read back the size before placing the window.
        if target.origin != original.origin { writePosition(target.origin, to: window) }
        if target.size != original.size { writeSize(target.size, to: window) }
        let current = try frame(of: window)
        var origin = target.origin
        if let bounds {
            if abs(target.maxX - bounds.maxX) < 1 { origin.x = bounds.maxX - current.width }
            if abs(target.maxY - bounds.maxY) < 1 { origin.y = bounds.maxY - current.height }
            origin = WindowGeometry.fit(CGRect(origin: origin, size: current.size), in: bounds).origin
        }
        if current.origin != origin { writePosition(origin, to: window) }
        let actual = try frame(of: window)
        guard actual != original else { throw WindowEngineError.refused }
        return actual
    }

    private func eligibleWindow(_ window: AXUIElement) throws -> AXUIElement {
        try requireAccessibility()
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier,
              attribute(kAXMinimizedAttribute, of: window) as? Bool != true else {
            throw WindowEngineError.noWindow
        }
        guard attribute("AXFullScreen", of: window) as? Bool != true else {
            throw WindowEngineError.fullScreen
        }
        return window
    }

    private func requireAccessibility() throws {
        guard AXIsProcessTrusted() else { throw WindowEngineError.permission }
    }

    private func remember(_ frame: CGRect, for window: AXUIElement) {
        revision += 1
        var entry = history[window] ?? History(frames: [], lastUsed: revision)
        entry.frames.append(frame)
        if entry.frames.count > 20 { entry.frames.removeFirst() }
        entry.lastUsed = revision
        history[window] = entry
        if history.count > 256, let oldest = history.min(by: { $0.value.lastUsed < $1.value.lastUsed }) {
            history.removeValue(forKey: oldest.key)
        }
    }

    private func writePosition(_ point: CGPoint, to window: AXUIElement) {
        var point = point
        if let value = AXValueCreate(.cgPoint, &point) {
            AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value)
        }
    }

    private func writeSize(_ size: CGSize, to window: AXUIElement) {
        var size = size
        if let value = AXValueCreate(.cgSize, &size) {
            AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value)
        }
    }

    private func attribute(_ name: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value
    }

    private func axElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private func axValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return (value as! AXValue)
    }

    private func overlap(_ a: CGRect, _ b: CGRect) -> CGFloat {
        let part = a.intersection(b)
        return part.isNull ? 0 : part.width * part.height
    }

    private func distance(from rect: CGRect, to display: CGRect) -> CGFloat {
        let dx = max(display.minX - rect.midX, 0, rect.midX - display.maxX)
        let dy = max(display.minY - rect.midY, 0, rect.midY - display.maxY)
        return dx * dx + dy * dy
    }
}
