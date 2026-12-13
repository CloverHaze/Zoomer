import AppKit
import ApplicationServices

@MainActor
final class SnapController: NSObject {
    private struct Edge: Equatable {
        let zone: SnapZone
        let displayID: UInt32
    }

    private struct Arrangement {
        let from: CGRect
        let to: CGRect
    }

    private enum Drop {
        case target(SnapDropTarget)
        case action(CustomAction)
        case folder([CustomAction])
    }

    private struct Drag {
        let window: AXUIElement
        let startPoint: CGPoint
        let startFrame: CGRect
        var restoreFrame: CGRect?
        var didMove = false
        var didRestore = false
        var edge: Edge?
        var enteredAt: TimeInterval = 0
        var layout: SavedLayout?
        var preferredDisplay: SnapDisplay?
        var drop: Drop?
    }

    private let engine: WindowEngine
    private let store: ActionStore
    private let overlay = SnapOverlay()
    private var monitor: Any?
    private var keyMonitor: Any?
    private var timer: Timer?
    private var drag: Drag?
    private var generation = 0
    private var snapped: [AXUIElement: Arrangement] = [:]

    var onPlacement: ((SnapDropTarget, AXUIElement, CGRect, @escaping (Bool) -> Void) -> Void)?
    var previewAction: ((CustomAction, CGRect, WindowDisplay) -> SnapDropTarget?)?
    var onAction: ((CustomAction, AXUIElement, CGRect) -> Void)?
    var onFolder: (([CustomAction], AXUIElement, CGRect) -> Void)?

    init(engine: WindowEngine, store: ActionStore) {
        self.engine = engine
        self.store = store
    }

    func start() {
        guard monitor == nil else { return }
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) {
            [weak self] event in
            MainActor.assumeIsolated { self?.observe(event) }
        }
        installKeyMonitor()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(cancel), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
    }

    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        cancel()
    }

    private func installKeyMonitor() {
        guard keyMonitor == nil, AXIsProcessTrusted() else { return }
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            MainActor.assumeIsolated { self?.observe(event) }
        }
    }

    @objc func cancel() {
        generation += 1
        clearDrag()
    }

    private func clearDrag() {
        timer?.invalidate()
        timer = nil
        drag = nil
        overlay.hide()
    }

    private func observe(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            if let point = event.cgEvent?.location { begin(at: point) }
        case .leftMouseUp:
            if let point = event.cgEvent?.location { finish(at: point) } else { cancel() }
        case .keyDown:
            if event.keyCode == 53 { cancel() } else { activateLayout(for: event) }
        default:
            break
        }
    }

    private func begin(at point: CGPoint) {
        cancel()
        let settings = store.snap
        guard (settings.enabled || settings.layoutHotkeys), AXIsProcessTrusted(),
              let window = try? engine.windowForMoveGesture(at: point),
              let frame = try? engine.frame(of: window), frame.insetBy(dx: -4, dy: -4).contains(point) else { return }
        if let previous = snapped[window], !SnapGeometry.approximatelyEqual(previous.to, frame) { snapped[window] = nil }
        engine.interruptAnimation(for: window)
        installKeyMonitor()
        let previous = settings.restoreOnDrag ? snapped[window]?.from : nil
        drag = Drag(window: window, startPoint: point, startFrame: frame, restoreFrame: previous)
        let timer = Timer(timeInterval: 1.0 / 30, target: self, selector: #selector(checkPointer), userInfo: nil, repeats: true)
        timer.tolerance = 0.005
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    @objc private func checkPointer() {
        guard let point = CGEvent(source: nil)?.location else { cancel(); return }
        if NSEvent.pressedMouseButtons & 1 == 0 {
            finish(at: point)
        } else {
            update(at: point)
        }
    }

    private func update(at point: CGPoint) {
        guard var state = drag else { return }
        if !state.didMove {
            let offset = CGPoint(x: point.x - state.startPoint.x, y: point.y - state.startPoint.y)
            guard hypot(offset.x, offset.y) >= 5,
                  let current = try? engine.frame(of: state.window) else { return }
            if SnapGeometry.didResize(from: state.startFrame, to: current) {
                cancel()
                return
            }
            guard SnapGeometry.didTranslate(from: state.startFrame, to: current, along: offset) else { return }
            state.didMove = true
            if let prior = state.restoreFrame {
                let restored = SnapGeometry.restoredFrame(prior, from: state.startFrame,
                                                           start: state.startPoint, pointer: point)
                if (try? engine.setFrame(restored, for: state.window, recordHistory: false)) != nil {
                    state.didRestore = true
                    snapped[state.window] = nil
                }
            }
        }

        let displays = engine.displays
        guard let display = displays.first(where: { $0.frame.contains(point) })
                ?? (try? engine.display(for: CGRect(origin: point, size: CGSize(width: 1, height: 1)))) else {
            clearDrag()
            return
        }
        let settings = store.snap
        if let layout = state.layout {
            let targets = SnapGeometry.dropTargets(for: layout, displays: displays.map(\.snapDisplay),
                                                   preferred: state.preferredDisplay ?? display.snapDisplay)
            let selection = targets.firstIndex { $0.frame.contains(point) }
            state.drop = selection.map { .target(targets[$0]) }
            overlay.show(targets, selected: selection, outlined: true)
            drag = state
            return
        }
        let neighbors = settings.ignoreSharedEdges ? displays.filter { $0.id != display.id }.map(\.frame) : []
        let zone = settings.enabled ? SnapGeometry.zone(at: point, on: display.frame, neighbors: neighbors) : nil
        let edge = zone.map { Edge(zone: $0, displayID: display.id) }
        let now = ProcessInfo.processInfo.systemUptime
        if edge != state.edge {
            state.edge = edge
            state.enteredAt = now
            state.drop = nil
            overlay.hide()
        }
        guard let zone, now - state.enteredAt >= settings.hoverDelay, let assignment = settings.assignments[zone] else {
            drag = state
            return
        }
        switch assignment {
        case let .command(command):
            if let region = command.region {
                let target = SnapGeometry.target(for: region, in: display.visibleFrame)
                state.drop = .target(target)
                overlay.show([target], selected: 0, outlined: false)
            }
        case let .action(id):
            if let action = store.tree.action(id) {
                switch action.configuration {
                case let .layout(layout):
                    if !layout.windows.isEmpty {
                        state.layout = layout
                        state.preferredDisplay = display.snapDisplay
                        drag = state
                        update(at: point)
                        return
                    }
                case .folder:
                    if !action.children.isEmpty { state.drop = .folder(action.children) }
                    if let region = zone.defaultCommand.region, state.drop != nil {
                        overlay.show([SnapGeometry.target(for: region, in: display.visibleFrame)], selected: 0, outlined: true)
                    }
                default:
                    let current = (try? engine.frame(of: state.window)) ?? state.startFrame
                    if let target = previewAction?(action, current, display) {
                        state.drop = .target(target)
                        overlay.show([target], selected: 0, outlined: false)
                    } else {
                        state.drop = .action(action)
                    }
                }
            }
        }
        drag = state
    }

    private func activateLayout(for event: NSEvent) {
        guard store.snap.layoutHotkeys, drag != nil, !event.isARepeat,
              let key = event.charactersIgnoringModifiers?.lowercased(),
              let point = CGEvent(source: nil)?.location else { return }
        update(at: point)
        guard var state = drag, state.didMove else { return }
        let flags = event.modifierFlags
        let mapping: [(ShortcutModifier, NSEvent.ModifierFlags)] = [
            (.control, .control), (.option, .option), (.shift, .shift), (.command, .command)
        ]
        let modifiers = Set(mapping.filter { flags.contains($0.1) }.map(\.0))
        guard let layout = matchingLayout(in: store.tree.roots, key: key, modifiers: modifiers),
              let display = try? engine.display(for: CGRect(origin: point, size: CGSize(width: 1, height: 1))) else { return }
        state.layout = layout
        state.preferredDisplay = display.snapDisplay
        drag = state
        update(at: point)
    }

    private func matchingLayout(in actions: [CustomAction], key: String, modifiers: Set<ShortcutModifier>) -> SavedLayout? {
        for action in actions {
            if case let .layout(layout) = action.configuration, !layout.windows.isEmpty,
               case let .hotKey(shortcutKey, keys) = action.shortcut,
               shortcutKey.lowercased() == key, Set(keys) == modifiers { return layout }
            if let nested = matchingLayout(in: action.children, key: key, modifiers: modifiers) { return nested }
        }
        return nil
    }

    private func finish(at point: CGPoint) {
        guard drag != nil else { return }
        update(at: point)
        guard let state = drag else { return }
        clearDrag()
        guard state.didMove, let drop = state.drop else { return }
        let original = state.didRestore ? state.restoreFrame ?? state.startFrame : state.startFrame
        let id = generation
        // Let the window server finish its native mouse-up before assigning the final frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.035) { [weak self] in
            guard let self, self.generation == id else { return }
            switch drop {
            case let .target(target):
                self.onPlacement?(target, state.window, original) { [weak self] succeeded in
                    if succeeded { self?.recordSnap(state.window, from: original) }
                }
            case let .action(action):
                self.onAction?(action, state.window, original)
            case let .folder(actions):
                self.onFolder?(actions, state.window, original)
            }
        }
    }

    func recordSnap(_ window: AXUIElement, from frame: CGRect) {
        guard let actual = try? engine.frame(of: window) else { return }
        snapped[window] = Arrangement(from: frame, to: actual)
        if snapped.count > 256, let other = snapped.keys.first(where: { !CFEqual($0, window) }) {
            snapped[other] = nil
        }
    }
}
