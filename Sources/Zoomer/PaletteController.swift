import AppKit
import ApplicationServices

@MainActor
final class PaletteController: NSObject {
    private final class ZoomShieldButton: NSButton {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private let engine: WindowEngine
    private let store: ActionStore
    private lazy var panel = PalettePanel()
    private let regionSelector = RegionSelector()
    private var shield: NSPanel?
    private var timer: Timer?
    private var candidate: (hit: TrafficButtonHit, entered: TimeInterval)?
    private var shown: TrafficButtonHit?
    private var blockedButton: CGRect?
    private var lastProbe: CGPoint?
    private var lastModifiers: NSEvent.ModifierFlags = []
    private var leftAt: TimeInterval?
    private var menuTracking = false
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var tapRetryAfter: TimeInterval = 0
    private var interceptedClick: TrafficButtonHit?
    private var consumeMouseUp = false

    var isSelectingRegion: Bool { regionSelector.isSelecting }

    var canRunAction: ((CustomAction) -> Bool)?
    var onAction: ((CustomAction, AXUIElement) -> Void)?
    var onCommand: ((PaletteCommand, AXUIElement) -> Void)?
    var onRegion: ((CGRect, AXUIElement) -> Void)?
    var onScreenRegion: ((SnapDropTarget, AXUIElement) -> Void)?
    var makeMenu: (([CustomAction], @escaping (CustomAction) -> Void) -> NSMenu)?

    init(engine: WindowEngine, store: ActionStore) {
        self.engine = engine
        self.store = store
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(reset), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
    }

    func start() {
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 0.04, target: self, selector: #selector(update), userInfo: nil, repeats: true)
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        stopTap()
        regionSelector.cancel()
        dismiss()
    }

    @objc func reset() {
        regionSelector.cancel()
        dismiss()
        blockedButton = nil
        lastProbe = nil
        tapRetryAfter = 0
    }

    @objc private func update() {
        let preferences = store.palette
        let now = ProcessInfo.processInfo.systemUptime
        if preferences.zoomClick != .fullScreen, AXIsProcessTrusted(), tap == nil, now >= tapRetryAfter {
            installTap()
            tapRetryAfter = now + 5
        } else if (preferences.zoomClick == .fullScreen || !AXIsProcessTrusted()) && !consumeMouseUp {
            stopTap()
        }
        guard !menuTracking, !regionSelector.isSelecting else { return }
        guard AXIsProcessTrusted(), preferences.enabled, let primaryTop = NSScreen.screens.first?.frame.maxY else {
            if shown != nil || candidate != nil { reset() }
            return
        }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: primaryTop - mouse.y)
        let modifiers = NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers != lastModifiers {
            lastModifiers = modifiers
            lastProbe = nil
        }
        guard preferences.shouldShow(commandHeld: modifiers.contains(.command)) else {
            dismiss()
            return
        }

        let pressed = NSEvent.pressedMouseButtons != 0
        if let shown {
            let inside = panel.frame.insetBy(dx: -4, dy: -4).contains(mouse)
                || shown.frame.insetBy(dx: -3, dy: -3).contains(point)
            if inside {
                leftAt = nil
            } else {
                if leftAt == nil { leftAt = now }
                if pressed || now - (leftAt ?? now) > 0.20 { dismiss() }
            }
            return
        }
        if pressed {
            if let candidate, shield != nil, candidate.hit.frame.contains(point) { return }
            discardCandidate()
            lastProbe = nil
            return
        }
        if let blockedButton {
            if blockedButton.contains(point) { return }
            self.blockedButton = nil
        }
        if let candidate, candidate.hit.frame.contains(point) {
            if now - candidate.entered >= preferences.hoverDelay {
                if let hit = engine.refreshedTrafficButton(candidate.hit, at: point) {
                    present(hit, preferences: preferences)
                } else {
                    discardCandidate()
                    lastProbe = point
                }
            }
            return
        }
        discardCandidate()
        guard point != lastProbe else { return }
        lastProbe = point
        if let hit = engine.trafficButton(at: point, matching: preferences.button) {
            candidate = (hit, now)
            if hit.button == .zoom { coverZoomButton(hit, primaryTop: primaryTop) }
            if preferences.hoverDelay == 0 { present(hit, preferences: preferences) }
        }
    }

    private func present(_ hit: TrafficButtonHit, preferences: PaletteSettings) {
        guard let primaryTop = NSScreen.screens.first?.frame.maxY,
              let screen = try? engine.display(for: hit.frame) else { return }
        shown = hit
        leftAt = nil
        let gridOnly = hit.button == .zoom
        let slots = gridOnly ? [] : preferences.slots.sorted { $0.key < $1.key }
        let firstColumn = slots.map { $0.key % PaletteSettings.columns }.min() ?? 0
        let firstRow = slots.map { $0.key / PaletteSettings.columns }.min() ?? 0
        var entries = gridOnly ? [regionPicker(for: hit, display: screen.id)] : [command(.revert, column: 0, row: 0)]
        for (index, slot) in slots {
            let column = index % PaletteSettings.columns - firstColumn + 1
            let row = index / PaletteSettings.columns - firstRow
            switch slot {
            case let .command(value): entries.append(command(value, column: column, row: row))
            case let .action(id):
                guard let action = store.tree.action(id) else { continue }
                let enabled = action.kind == .folder ? !action.children.isEmpty
                    : (action.kind == .useGrid || canRunAction?(action) == true)
                let image = NSImage(systemSymbolName: action.kind.symbol, accessibilityDescription: action.title) ?? NSImage()
                entries.append(.init(column: column, row: row, title: action.title, image: image, enabled: enabled) {
                    [weak self] button in self?.select(action, from: button)
                })
            }
        }
        if !gridOnly, preferences.customMenu, !slots.contains(where: { $0.value == .command(.actions) }) {
            entries.append(command(.actions, column: (entries.map(\.column).max() ?? 0) + 1, row: 0))
        }
        let grid = !gridOnly && preferences.standardGrid ? standardGrid(for: hit) : nil
        panel.onRegion = { [weak self] region in
            guard let self, let shown = self.shown else { return }
            self.finish(shown)
            self.onRegion?(region, shown.window)
        }
        panel.configure(entries: entries, scale: preferences.iconScale,
                        grid: grid, compact: preferences.gridSize == .compact)
        positionPanel(hit: hit, visibleFrame: screen.visibleFrame, primaryTop: primaryTop)
        panel.orderFrontRegardless()
    }

    private func regionPicker(for hit: TrafficButtonHit, display: CGDirectDisplayID) -> PalettePanel.Entry {
        let title = "Select Region"
        let icon = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: title) ?? PaletteCommand.grid.image
        return .init(column: 0, row: 0, title: title, image: icon, enabled: true) { [weak self] _ in
            guard let self else { return }
            self.finish(hit)
            self.regionSelector.begin(preferredDisplay: display) { [weak self] target in
                self?.onScreenRegion?(target, hit.window)
            }
        }
    }

    private func command(_ action: PaletteCommand, column: Int, row: Int) -> PalettePanel.Entry {
        PalettePanel.Entry(column: column, row: row, title: action.title, image: action.image,
                           enabled: action != .actions || !store.tree.roots.isEmpty) { [weak self] button in
            guard let self, let hit = self.shown else { return }
            switch action {
            case .actions: self.openMenu(self.store.tree.roots, from: button)
            case .grid: self.openGrid(self.standardGrid(for: hit))
            default:
                self.finish(hit)
                self.onCommand?(action, hit.window)
            }
        }
    }

    private func select(_ action: CustomAction, from button: NSButton?) {
        guard let hit = shown else { return }
        switch action.configuration {
        case .folder:
            if let button { openMenu(action.children, from: button) }
        case let .useGrid(landscape, portrait):
            openGrid(usesPortrait(hit) ? portrait : landscape)
        default:
            finish(hit)
            onAction?(action, hit.window)
        }
    }

    private func openMenu(_ actions: [CustomAction], from button: NSButton) {
        guard let menu = makeMenu?(actions, { [weak self] in self?.select($0, from: nil) }) else { return }
        menuTracking = true
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
        menuTracking = false
        leftAt = nil
    }

    private func openGrid(_ grid: GridSize) {
        guard let hit = shown, let primaryTop = NSScreen.screens.first?.frame.maxY,
              let screen = try? engine.display(for: hit.frame) else { return }
        panel.setGrid(grid)
        positionPanel(hit: hit, visibleFrame: screen.visibleFrame, primaryTop: primaryTop)
    }

    private func usesPortrait(_ hit: TrafficButtonHit) -> Bool {
        guard let bounds = try? engine.display(for: hit.frame).visibleFrame else { return false }
        return bounds.height > bounds.width
    }

    private func standardGrid(for hit: TrafficButtonHit) -> GridSize {
        usesPortrait(hit) ? GridSize(columns: 8, rows: 12) : GridSize()
    }

    private func positionPanel(hit: TrafficButtonHit, visibleFrame: CGRect, primaryTop: CGFloat) {
        let popup = WindowGeometry.paletteFrame(size: panel.frame.size, near: hit.frame, in: visibleFrame)
        panel.setFrameOrigin(WindowGeometry.flip(popup, primaryTop: primaryTop).origin)
    }

    private func coverZoomButton(_ hit: TrafficButtonHit, primaryTop: CGFloat) {
        let rect = WindowGeometry.flip(hit.frame, primaryTop: primaryTop)
        let shield = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        shield.level = .popUpMenu
        shield.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        shield.hidesOnDeactivate = false
        shield.hasShadow = false
        shield.isOpaque = false
        shield.backgroundColor = .clear
        let button = ZoomShieldButton(frame: NSRect(origin: .zero, size: rect.size))
        button.isBordered = false
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.018).cgColor
        button.setAccessibilityLabel("Zoom")
        button.target = self
        button.action = #selector(clickShield)
        shield.contentView = button
        self.shield = shield
        shield.orderFrontRegardless()
    }

    @objc private func clickShield() {
        guard let hit = shown ?? candidate?.hit else { return }
        finish(hit)
        performZoomClick(for: hit)
    }

    private func performZoomClick(for hit: TrafficButtonHit) {
        switch store.palette.zoomClick {
        case .fullScreen: onCommand?(.fullScreen, hit.window)
        case .fill: onCommand?(.fill, hit.window)
        case .ignore: break
        }
    }

    private func finish(_ hit: TrafficButtonHit) {
        blockedButton = hit.frame.insetBy(dx: -2, dy: -2)
        dismiss()
    }

    private func discardCandidate() {
        candidate = nil
        shield?.orderOut(nil)
        shield = nil
    }

    private func dismiss() {
        if shown != nil { panel.orderOut(nil) }
        shown = nil
        discardCandidate()
        lastProbe = nil
        leftAt = nil
    }

    private func installTap() {
        let mask = (CGEventMask(1) << CGEventType.leftMouseDown.rawValue)
            | (CGEventMask(1) << CGEventType.leftMouseUp.rawValue)
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let controller = Unmanaged<PaletteController>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated { controller.handleClick(type: type, event: event) }
        }, userInfo: Unmanaged.passUnretained(self).toOpaque()),
              let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else { return }
        self.tap = tap
        tapSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
    }

    private func stopTap() {
        if let tap { CFMachPortInvalidate(tap) }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        interceptedClick = nil
        consumeMouseUp = false
    }

    private func handleClick(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            interceptedClick = nil
            consumeMouseUp = false
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if type == .leftMouseUp, consumeMouseUp {
            let hit = interceptedClick
            interceptedClick = nil
            consumeMouseUp = false
            if let hit, hit.frame.contains(event.location) {
                DispatchQueue.main.async { [weak self] in
                    self?.finish(hit)
                    self?.performZoomClick(for: hit)
                }
            }
            return nil
        } else if type == .leftMouseDown, !regionSelector.isSelecting, store.palette.zoomClick != .fullScreen,
                  !(event.flags.contains(.maskCommand) && store.palette.preference == .zoomer) {
            let point = event.location
            let hit: TrafficButtonHit?
            if let hovered = shown ?? candidate?.hit, hovered.button == .zoom, hovered.frame.contains(point) {
                hit = hovered
            } else {
                hit = engine.trafficButton(at: point, matching: .zoom)
            }
            if let hit {
                interceptedClick = hit
                consumeMouseUp = true
                return nil
            }
        }
        return Unmanaged.passUnretained(event)
    }
}
