import AppKit
import ApplicationServices

struct WindowDisplay {
    let id: CGDirectDisplayID
    let frame: CGRect
    let visibleFrame: CGRect

    var snapDisplay: SnapDisplay { SnapDisplay(id: id, frame: frame, visibleFrame: visibleFrame) }
}

struct TrafficButtonHit {
    let window: AXUIElement
    let control: AXUIElement
    let button: TrafficButton
    let frame: CGRect
}

enum WindowEngineError: LocalizedError {
    case permission, noWindow, fullScreen, noDisplay, noDisplayInDirection, refused, noHistory
    case noLayoutWindows, partialLayout(Int, Int), emptyChain

    var errorDescription: String? {
        switch self {
        case .permission: return "Enable Accessibility in System Settings to arrange windows."
        case .noWindow: return "Select a window in another app and try again."
        case .fullScreen: return "Exit full screen before arranging this window."
        case .noDisplay: return "Zoomer couldn’t find a display for this window."
        case .noDisplayInDirection: return "There’s no display in the selected direction."
        case .refused: return "This window couldn’t be moved or resized as requested."
        case .noHistory: return "There’s no previous frame for this window."
        case .noLayoutWindows: return "No open windows match this saved layout."
        case let .partialLayout(placed, total): return "Zoomer placed \(placed) of \(total) saved windows."
        case .emptyChain: return "Add an action to the chain before running it."
        }
    }
}

@MainActor
final class WindowEngine: NSObject {
    private struct History {
        var frames: [CGRect]
        var lastUsed: UInt64
    }

    private struct Animation {
        let timer: Timer
        let original: CGRect
        let historyFrame: CGRect
        let target: CGRect
        let bounds: CGRect
        let started: TimeInterval
        let complete: (Result<Bool, Error>) -> Void
    }

    private var animations: [AXUIElement: Animation] = [:]
    private var history: [AXUIElement: History] = [:]
    private var revision: UInt64 = 0
    private var recentWindows: [AXUIElement] = []

    private struct VisibleWindow {
        let element: AXUIElement
        let saved: SavedWindow
    }

    var recentExternalWindow: AXUIElement? {
        recentWindows.first { (try? frame(of: eligibleWindow($0))) != nil }
    }

    func recordFocusedWindow() {
        guard let focused = try? frontmostWindow() else { return }
        if let first = recentWindows.first, CFEqual(first, focused) { return }
        recentWindows.removeAll { CFEqual($0, focused) }
        recentWindows.insert(focused, at: 0)
        if recentWindows.count > 128 { recentWindows.removeLast() }
    }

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

    func frontmostWindow(in application: NSRunningApplication? = nil, allowFullScreen: Bool = false) throws -> AXUIElement {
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
        return try eligibleWindow(window, allowFullScreen: allowFullScreen)
    }

    func windowUnderMouse() throws -> AXUIElement {
        guard let mouse = CGEvent(source: nil)?.location else { throw WindowEngineError.noWindow }
        return try eligibleWindow(containingWindow(of: element(at: mouse)))
    }

    func windowForMoveGesture(at point: CGPoint) throws -> AXUIElement {
        try eligibleWindow(containingWindow(of: element(at: point)))
    }

    func captureVisibleWindows() throws -> [SavedWindow] {
        try visibleWindows().map(\.saved)
    }

    func restoreLayout(_ layout: SavedLayout, active: AXUIElement) throws {
        let captured = layout.activeWindows
        guard !captured.isEmpty else { throw WindowEngineError.noLayoutWindows }
        var candidates = try visibleWindows()
        if layout.matching == .anyWindowActiveFirst {
            let order = [active] + recentWindows
            let ranks = order.enumerated().reduce(into: [AXUIElement: Int]()) { map, element in
                if map[element.element] == nil { map[element.element] = element.offset }
            }
            candidates = candidates.enumerated().sorted {
                let left = ranks[$0.element.element] ?? (order.count + $0.offset)
                let right = ranks[$1.element.element] ?? (order.count + $1.offset)
                return left < right
            }.map(\.element)
        }
        let mappings = LayoutMatcher.match(captured, to: candidates.map(\.saved), mode: layout.matching)
        guard !mappings.isEmpty else { throw WindowEngineError.noLayoutWindows }
        let preferred = try display(for: frame(of: active)).snapDisplay
        let displays = displays.map(\.snapDisplay)
        var placed = 0
        for mapping in mappings {
            guard let destination = SnapGeometry.dropTarget(for: captured[mapping.savedIndex],
                adapting: layout.adaptToDisplays, displays: displays, preferred: preferred) else { continue }
            do {
                try setFrame(destination.frame, for: candidates[mapping.currentIndex].element, inside: destination.bounds)
                placed += 1
            } catch {
                continue
            }
        }
        if placed < captured.count { throw WindowEngineError.partialLayout(placed, captured.count) }
    }

    private func visibleWindows() throws -> [VisibleWindow] {
        try requireAccessibility()
        guard let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] else { return [] }
        var saved: [VisibleWindow] = []
        var windowsByPID: [pid_t: [AXUIElement]] = [:]
        var used = Set<AXUIElement>()
        for info in infos {
            guard (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let pid = (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value,
                  pid != ProcessInfo.processInfo.processIdentifier,
                  let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
                  let app = NSRunningApplication(processIdentifier: pid),
                  app.activationPolicy == .regular else { continue }
            if windowsByPID[pid] == nil {
                let application = AXUIElementCreateApplication(pid)
                windowsByPID[pid] = (attribute(kAXWindowsAttribute, of: application) as? [AXUIElement]) ?? []
            }
            guard let match = windowsByPID[pid]?.enumerated().first(where: { _, window in
                guard !used.contains(window), let frame = try? frame(of: window) else { return false }
                return SnapGeometry.approximatelyEqual(frame, bounds)
            }), let window = try? eligibleWindow(match.element),
                  let frame = try? frame(of: window), let display = try? display(for: frame) else { continue }
            used.insert(window)
            let obstructed = saved.contains { prior in
                let intersection = prior.saved.frame.intersection(frame)
                return !intersection.isNull && intersection.width > 2 && intersection.height > 2
            }
            let entry = SavedWindow(frame: frame, displayFrame: display.visibleFrame, displayID: display.id,
                                    bundleIdentifier: app.bundleIdentifier,
                                    title: attribute(kAXTitleAttribute, of: window) as? String,
                                    appWindowIndex: match.offset, isObstructed: obstructed)
            saved.append(VisibleWindow(element: window, saved: entry))
        }
        return saved
    }

    func trafficButton(at point: CGPoint, matching button: TrafficButton) -> TrafficButtonHit? {
        guard let element = try? element(at: point) else { return nil }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier,
              let window = try? eligibleWindow(containingWindow(of: element)) else { return nil }
        let attributeName: String
        switch button {
        case .zoom: attributeName = kAXZoomButtonAttribute
        case .minimize: attributeName = kAXMinimizeButtonAttribute
        case .close: attributeName = kAXCloseButtonAttribute
        }
        guard let control = axElement(attribute(attributeName, of: window)),
              attribute(kAXEnabledAttribute, of: control) as? Bool != false,
              let frame = try? frame(of: control), frame.contains(point) else { return nil }
        return TrafficButtonHit(window: window, control: control, button: button, frame: frame)
    }

    func refreshedTrafficButton(_ hit: TrafficButtonHit, at point: CGPoint) -> TrafficButtonHit? {
        guard (try? eligibleWindow(hit.window)) != nil,
              attribute(kAXEnabledAttribute, of: hit.control) as? Bool != false,
              let frame = try? frame(of: hit.control), frame.contains(point) else { return nil }
        return TrafficButtonHit(window: hit.window, control: hit.control, button: hit.button, frame: frame)
    }

    func toggleFullScreen(_ window: AXUIElement) throws {
        try requireAccessibility()
        let fullScreenAttribute = "AXFullScreen"
        if let fullScreen = attribute(fullScreenAttribute, of: window) as? Bool,
           AXUIElementSetAttributeValue(window, fullScreenAttribute as CFString,
                                        fullScreen ? kCFBooleanFalse : kCFBooleanTrue) == .success {
            return
        }
        if let button = axElement(attribute(kAXZoomButtonAttribute, of: window)),
           AXUIElementPerformAction(button, kAXPressAction as CFString) == .success { return }
        throw WindowEngineError.refused
    }

    private func element(at point: CGPoint) throws -> AXUIElement {
        try requireAccessibility()
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, 0.09)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(point.x), Float(point.y), &hit) == .success,
              let hit else { throw WindowEngineError.noWindow }
        return hit
    }

    private func containingWindow(of element: AXUIElement) throws -> AXUIElement {
        if let window = axElement(attribute(kAXWindowAttribute, of: element)) { return window }
        var ancestor: AXUIElement? = element
        for _ in 0..<12 {
            guard let current = ancestor else { break }
            if attribute(kAXRoleAttribute, of: current) as? String == kAXWindowRole { return current }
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

    func setFrame(_ target: CGRect, for window: AXUIElement, inside bounds: CGRect? = nil,
                  previousFrame: CGRect? = nil, recordHistory: Bool = true) throws {
        interruptAnimation(for: window)
        let original = try frame(of: eligibleWindow(window))
        let result = try apply(target, to: window, from: original, inside: bounds)
        if recordHistory, result != original { remember(previousFrame ?? original, for: window) }
    }

    func animate(_ target: CGRect, for window: AXUIElement, inside bounds: CGRect,
                 previousFrame: CGRect? = nil, complete: @escaping (Result<Bool, Error>) -> Void) throws {
        interruptAnimation(for: window)
        let original = try frame(of: eligibleWindow(window))
        guard original != target else { complete(.success(true)); return }
        let timer = Timer(timeInterval: 1.0 / 60, target: self, selector: #selector(animationTick(_:)),
                          userInfo: window, repeats: true)
        timer.tolerance = 0.002
        animations[window] = Animation(timer: timer, original: original, historyFrame: previousFrame ?? original,
                                       target: target, bounds: bounds, started: ProcessInfo.processInfo.systemUptime,
                                       complete: complete)
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc private func animationTick(_ timer: Timer) {
        guard let window = axElement(timer.userInfo as CFTypeRef?),
              let animation = animations[window], animation.timer === timer else { return }
        let progress = (ProcessInfo.processInfo.systemUptime - animation.started) / WindowAnimation.duration
        if progress >= 1 {
            finishAnimation(for: window, target: animation.target, bounds: animation.bounds)
            return
        }
        guard let current = try? frame(of: window) else { return }
        let step = WindowAnimation.frame(from: animation.original, to: animation.target, progress: progress)
        _ = try? apply(step, to: window, from: current, inside: nil)
    }

    private func finishAnimation(for window: AXUIElement, target: CGRect, bounds: CGRect) {
        guard let animation = animations.removeValue(forKey: window) else { return }
        animation.timer.invalidate()
        do {
            let current = try frame(of: eligibleWindow(window))
            let actual = try apply(target, to: window, from: current, inside: bounds)
            if actual != animation.original { remember(animation.historyFrame, for: window) }
            animation.complete(.success(true))
        } catch {
            if let actual = try? frame(of: window), actual != animation.original {
                remember(animation.historyFrame, for: window)
                // Some apps reached their size limit during interpolation.
                if let error = error as? WindowEngineError, case .refused = error { animation.complete(.success(true)); return }
            }
            animation.complete(.failure(error))
        }
    }

    func interruptAnimation(for window: AXUIElement) {
        guard let animation = animations.removeValue(forKey: window) else { return }
        animation.timer.invalidate()
        if let actual = try? frame(of: window), actual != animation.original { remember(animation.historyFrame, for: window) }
        animation.complete(.success(false))
    }

    func stopAnimations() {
        for window in Array(animations.keys) { interruptAnimation(for: window) }
    }

    func recordGesture(from original: CGRect, for window: AXUIElement) {
        if let actual = try? frame(of: window), actual != original { remember(original, for: window) }
    }

    func setHoverFrame(_ target: CGRect, for window: AXUIElement, fixedCorner: CGPoint) throws {
        interruptAnimation(for: window)
        let original = try frame(of: eligibleWindow(window))
        _ = try apply(target, to: window, from: original, inside: nil, fixedCorner: fixedCorner)
    }

    func revert(_ window: AXUIElement) throws {
        interruptAnimation(for: window)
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
                       inside bounds: CGRect?, fixedCorner: CGPoint? = nil) throws -> CGRect {
        guard target.width > 0, target.height > 0, target.width.isFinite, target.height.isFinite,
              target.origin.x.isFinite, target.origin.y.isFinite else { throw WindowEngineError.refused }
        if target == original { return original }
        // Some applications clamp size to their own limits. Read back the size before placing the window.
        if target.origin != original.origin { writePosition(target.origin, to: window) }
        if target.size != original.size { writeSize(target.size, to: window) }
        let current = try frame(of: window)
        var origin = target.origin
        if let fixedCorner {
            origin.x = target.minX + (target.width - current.width) * fixedCorner.x
            origin.y = target.minY + (target.height - current.height) * fixedCorner.y
        }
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

    private func eligibleWindow(_ window: AXUIElement, allowFullScreen: Bool = false) throws -> AXUIElement {
        try requireAccessibility()
        var pid: pid_t = 0
        guard AXUIElementGetPid(window, &pid) == .success,
              pid != ProcessInfo.processInfo.processIdentifier,
              attribute(kAXMinimizedAttribute, of: window) as? Bool != true else {
            throw WindowEngineError.noWindow
        }
        guard allowFullScreen || attribute("AXFullScreen", of: window) as? Bool != true else {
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
