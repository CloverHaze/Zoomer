import AppKit
import ApplicationServices

enum KeyboardWindowCommand {
    case move(WindowAnchor), half(WindowAnchor), edge(WindowAnchor)
    case revert, fill, center, grid
}

@MainActor
final class KeyboardController: NSObject {
    private struct Navigation {
        var folders: [CustomAction] = []
        var selected: Int = 0

        var title: String { folders.last?.title ?? "Custom Actions" }
        func actions(in tree: ActionTree) -> [CustomAction] { folders.last?.children ?? tree.roots }
    }

    private let engine: WindowEngine
    private let store: ActionStore
    private lazy var hud = KeyboardHUD()
    private var target: AXUIElement?
    private var navigation: Navigation?
    private var timer: Timer?
    private var clickMonitor: Any?
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var swallowed = Set<UInt16>()

    var onCommand: ((KeyboardWindowCommand, AXUIElement) -> Void)?
    var onAction: ((CustomAction, AXUIElement) -> Void)?
    var canRunAction: ((CustomAction) -> Bool)?
    var shouldStart: (() -> Bool)?

    var isActive: Bool { target != nil }

    init(engine: WindowEngine, store: ActionStore) {
        self.engine = engine
        self.store = store
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1, target: self, selector: #selector(refreshTap), userInfo: nil, repeats: true)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(close), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        refreshTap()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        removeTap()
        close()
    }

    @objc func close() {
        if target != nil { hud.orderOut(nil) }
        target = nil
        navigation = nil
    }

    @objc private func refreshTap() {
        guard store.input.keyboard.enabled, AXIsProcessTrusted() else {
            if swallowed.isEmpty { removeTap() }
            close()
            return
        }
        guard tap == nil else { return }
        let events = (CGEventMask(1) << CGEventType.keyDown.rawValue) | (CGEventMask(1) << CGEventType.keyUp.rawValue)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: events, callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<KeyboardController>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated {
                controller.handle(type, event) ? nil : Unmanaged.passUnretained(event)
            }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, 0) else { return }
        self.tap = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
    }

    private func removeTap() {
        if let tap { CFMachPortInvalidate(tap) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        tap = nil
        source = nil
        swallowed.removeAll()
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            swallowed.removeAll()
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return false
        }
        let code = UInt16(clamping: event.getIntegerValueField(.keyboardEventKeycode))
        if type == .keyUp { return swallowed.remove(code) != nil }
        guard type == .keyDown, store.input.keyboard.enabled,
              let keyEvent = NSEvent(cgEvent: event) else { return false }
        let repeated = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let modifiers = Set(ShortcutModifier.allCases.filter { keyEvent.modifierFlags.contains($0.flag) })
        let key = code == 49 ? "space" : (keyEvent.charactersIgnoringModifiers?.lowercased() ?? "")
        let settings = store.input.keyboard
        if settings.controller.matches(key: key, modifiers: modifiers)
            || settings.customActions.matches(key: key, modifiers: modifiers) {
            guard shouldStart?() != false else { return false }
            swallowed.insert(code)
            if !repeated {
                let list = settings.customActions.matches(key: key, modifiers: modifiers)
                DispatchQueue.main.async { [weak self] in self?.toggle(showActions: list) }
            }
            return true
        }
        if !modifiers.isEmpty, shouldStart?() != false,
           let action = hotkeyAction(for: key, modifiers: modifiers, in: store.tree.roots) {
            swallowed.insert(code)
            if !repeated {
                DispatchQueue.main.async { [weak self] in self?.runHotkeyAction(action) }
            }
            return true
        }
        guard isActive else { return false }
        if code == 53 {
            swallowed.insert(code)
            DispatchQueue.main.async { [weak self] in self?.close() }
            return true
        }
        if navigation != nil, modifiers.isEmpty, [36, 49, 51, 123, 124, 125, 126].contains(code) {
            swallowed.insert(code)
            DispatchQueue.main.async { [weak self] in self?.navigate(code) }
            return true
        }
        if modifiers.isEmpty, let action = action(for: key, in: navigation?.actions(in: store.tree) ?? store.tree.roots) {
            swallowed.insert(code)
            if !repeated { DispatchQueue.main.async { [weak self] in self?.choose(action) } }
            return true
        }
        if navigation == nil, let command = command(for: code, modifiers: modifiers) {
            swallowed.insert(code)
            if !repeated || (123...126).contains(code) {
                DispatchQueue.main.async { [weak self] in
                    guard let self, let target = self.target else { return }
                    self.onCommand?(command, target)
                }
            }
            return true
        }
        return false
    }

    private func command(for code: UInt16, modifiers: Set<ShortcutModifier>) -> KeyboardWindowCommand? {
        let directions: [UInt16: WindowAnchor] = [123: .left, 124: .right, 125: .bottom, 126: .top]
        if let direction = directions[code] {
            switch modifiers {
            case []: return .move(direction)
            case [.command]: return .half(direction)
            case [.option]: return .edge(direction)
            default: return nil
            }
        }
        guard modifiers.isEmpty else { return nil }
        switch code {
        case 36, 76: return .revert
        case 49: return .fill
        case 48: return .center
        case 5: return .grid
        default: return nil
        }
    }

    private func action(for key: String, in items: [CustomAction]) -> CustomAction? {
        guard !key.isEmpty else { return nil }
        for item in items {
            if case let .key(assigned) = item.shortcut, assigned.lowercased() == key { return item }
            if navigation == nil, let nested = action(for: key, in: item.children) { return nested }
        }
        return nil
    }

    private func hotkeyAction(for key: String, modifiers: Set<ShortcutModifier>,
                              in actions: [CustomAction]) -> CustomAction? {
        for action in actions {
            if navigable(action), case let .hotKey(assigned, flags) = action.shortcut,
               assigned.lowercased() == key, Set(flags) == modifiers { return action }
            if let nested = hotkeyAction(for: key, modifiers: modifiers, in: action.children) { return nested }
        }
        return nil
    }

    private func runHotkeyAction(_ action: CustomAction) {
        if target != nil { choose(action); return }
        guard let window = try? engine.frontmostWindow(allowFullScreen: action.kind == .toggleFullScreen) else {
            NSSound.beep()
            return
        }
        if action.kind == .folder {
            target = window
            choose(action)
        } else {
            onAction?(action, window)
        }
    }

    private func toggle(showActions: Bool) {
        if target != nil, (navigation != nil) == showActions { close(); return }
        if target == nil { target = try? engine.frontmostWindow() }
        guard target != nil else { NSSound.beep(); return }
        navigation = showActions ? Navigation() : nil
        refreshHUD()
    }

    private func navigable(_ action: CustomAction) -> Bool {
        action.kind == .folder || canRunAction?(action) == true
    }

    private func navigate(_ key: UInt16) {
        guard var current = navigation else { return }
        let items = current.actions(in: store.tree).filter(navigable)
        switch key {
        case 123, 51:
            if !current.folders.isEmpty { current.folders.removeLast() }
            else { navigation = nil; refreshHUD(); return }
            current.selected = 0
        case 125, 126:
            guard !items.isEmpty else { return }
            let change = key == 125 ? 1 : -1
            current.selected = (current.selected + change + items.count) % items.count
        case 124, 36, 49:
            if items.indices.contains(current.selected) { choose(items[current.selected]) }
            return
        default:
            return
        }
        navigation = current
        refreshHUD()
    }

    private func choose(_ action: CustomAction) {
        guard let target else { return }
        if action.kind == .folder {
            var current = navigation ?? Navigation()
            current.folders.append(action)
            current.selected = 0
            navigation = current
            refreshHUD()
        } else if canRunAction?(action) == true {
            let closeAfterRun = navigation != nil
            if closeAfterRun { close() }
            onAction?(action, target)
        } else {
            NSSound.beep()
        }
    }

    private func refreshHUD() {
        guard let target else { return }
        let display = (try? engine.frame(of: target)).flatMap { try? engine.display(for: $0) }
        let screen = NSScreen.screens.first { screen in
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return number?.uint32Value == display?.id
        } ?? NSScreen.main
        guard let screen else { close(); return }
        if let navigation {
            let actions = navigation.actions(in: store.tree)
            let selectable = actions.filter(navigable)
            let selected = selectable.indices.contains(navigation.selected) ? selectable[navigation.selected].id : nil
            let maxRows = max(3, min(14, Int((screen.visibleFrame.height - 76) / 31)))
            let selectedRow = actions.firstIndex { $0.id == selected } ?? 0
            let lower = min(max(0, selectedRow - maxRows / 2), max(0, actions.count - maxRows))
            let rows = actions.dropFirst(lower).prefix(maxRows).map { action in
                let shortcut: String?
                if case let .key(key) = action.shortcut { shortcut = key.uppercased() } else { shortcut = nil }
                return KeyboardHUD.Row(id: action.id, title: action.title, symbol: action.kind.symbol,
                                       folder: action.kind == .folder, shortcut: shortcut,
                                       selected: action.id == selected, kind: action.kind)
            }
            hud.showActions(title: navigation.title, rows: rows, on: screen)
        } else {
            hud.showControls(on: screen, legend: store.input.keyboard.showLegend ? legend : [])
        }
    }

    private var legend: [KeyboardHUD.LegendRow] {
        let builtIn: [KeyboardHUD.LegendRow] = [
            .init(key: "Arrow keys", title: "Move · Confine to Display", symbol: "arrow.left.and.right"),
            .init(key: "⌘ + Arrow keys", title: "Half Screen", symbol: "rectangle.lefthalf.filled"),
            .init(key: "⌥ + Arrow keys", title: "Move to Edge", symbol: "rectangle.inset.filled"),
            .init(key: "Return", title: "Revert", symbol: "arrow.uturn.backward"),
            .init(key: "Space", title: "Fill Screen", symbol: "rectangle.fill"),
            .init(key: "Tab", title: "Center", symbol: "dot.scope"),
            .init(key: "G", title: "Use Grid", symbol: "square.grid.3x3")
        ]
        var keys = Set<String>()
        var custom: [KeyboardHUD.LegendRow] = []
        func append(_ actions: [CustomAction]) {
            for action in actions {
                if case let .key(key) = action.shortcut, keys.insert(key.lowercased()).inserted, navigable(action) {
                    custom.append(.init(key: key.uppercased(), title: action.title, symbol: action.kind.symbol))
                }
                append(action.children)
            }
        }
        append(store.tree.roots)
        return builtIn + custom.prefix(6)
    }
}
