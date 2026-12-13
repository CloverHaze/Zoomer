import ApplicationServices
import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Action {
        case fill, center, revert, fullScreen
        case zone(columns: Int, rows: Int, x: Int, y: Int)
        case move(dx: CGFloat, dy: CGFloat)
        case resize(factor: CGFloat)
        case fixedSize(CGSize), region(CGRect, targets: [RegionTarget] = []), edge(WindowAnchor), display(DisplayDirection)
        case custom(CustomAction)
    }

    private let engine = WindowEngine()
    private let store = ActionStore()
    private var focusTimer: Timer?
    private var chainProgress = ChainProgress<AXUIElement>()
    private var combinedChains: Set<UUID> = []
    private struct PaletteMenuSelection {
        let action: CustomAction
        let select: (CustomAction) -> Void
    }

    private lazy var palette: PaletteController = {
        let controller = PaletteController(engine: engine, store: store)
        controller.canRunAction = { [weak self] in self?.operation(for: $0) != nil }
        controller.onAction = { [weak self] action, window in
            guard let self, let operation = self.operation(for: action) else { return }
            self.run(operation, on: window)
        }
        controller.onCommand = { [weak self] command, window in self?.runPaletteCommand(command, on: window) }
        controller.onRegion = { [weak self] region, window in self?.run(.region(region), on: window) }
        controller.onScreenRegion = { [weak self] target, window in
            guard let self else { return }
            self.place(target, on: window)
        }
        controller.makeMenu = { [weak self] actions, select in
            let menu = NSMenu()
            self?.addCustomActions(actions, to: menu, paletteSelect: select)
            return menu
        }
        return controller
    }()
    private lazy var snap: SnapController = {
        let controller = SnapController(engine: engine, store: store)
        controller.onPlacement = { [weak self] target, window, original, complete in
            self?.place(target, on: window, previousFrame: original, complete: complete)
        }
        controller.previewAction = { [weak self] action, frame, display in
            guard let self, let operation = self.operation(for: action) else { return nil }
            return try? self.placement(for: operation, current: frame, display: display)
        }
        controller.onAction = { [weak self] action, window, original in
            self?.runSnapAction(action, for: window, from: original)
        }
        controller.onFolder = { [weak self] actions, window, original in
            guard let self else { return }
            let menu = NSMenu()
            self.addCustomActions(actions, to: menu, paletteSelect: { [weak self] action in
                self?.runSnapAction(action, for: window, from: original)
            })
            menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        }
        return controller
    }()
    private lazy var keyboard: KeyboardController = {
        let controller = KeyboardController(engine: engine, store: store)
        controller.canRunAction = { [weak self] action in self?.operation(for: action) != nil }
        controller.onAction = { [weak self] action, window in
            guard let self, let operation = self.operation(for: action) else { return }
            self.run(operation, on: window)
        }
        controller.onCommand = { [weak self] command, window in self?.runKeyboardCommand(command, on: window) }
        controller.shouldStart = { [weak self] in
            !NSApp.isActive && NSEvent.pressedMouseButtons == 0 && self?.palette.isSelectingRegion != true
        }
        return controller
    }()
    private lazy var hover: HoverController = {
        let controller = HoverController(engine: engine, store: store)
        controller.isPaused = { [weak self] in
            self?.keyboard.isActive == true || self?.palette.isSelectingRegion == true
        }
        return controller
    }()
    private lazy var settings: SettingsWindow = {
        let controller = SettingsWindow(store: store)
        controller.onPermissions = { [weak self] in self?.showPermissions() }
        controller.onShowAppearance = { [weak self] in self?.showAppearance() }
        controller.onActionsChanged = { [weak self] in
            self?.refreshMenu()
            self?.palette.reset()
            self?.snap.cancel()
            self?.keyboard.close()
            self?.chainProgress.reset()
        }
        controller.onPaletteChanged = { [weak self] in self?.palette.reset() }
        controller.onSnapChanged = { [weak self] in self?.snap.cancel() }
        controller.onInputChanged = { [weak self] in
            self?.hover.reset()
            self?.keyboard.close()
        }
        controller.captureWindows = { [weak self] in try self?.engine.captureVisibleWindows() ?? [] }
        controller.captureWindowSize = { [weak self] in
            guard let self else { throw WindowEngineError.noWindow }
            let window = (try? self.engine.frontmostWindow()) ?? self.engine.recentExternalWindow
            guard let window else { throw WindowEngineError.noWindow }
            return try self.engine.frame(of: window).size
        }
        return controller
    }()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var permissions = PermissionsWindow()
    private lazy var appearanceWindow = AppearanceWindow(store: store) { [weak self] in
        self?.applyAppearance()
    }
    private var targetApplication: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Zoomer")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "Zoomer"
        refreshMenu()
        applyAppearance()
        palette.start()
        snap.start()
        keyboard.start()
        hover.start()
        let focusTimer = Timer(timeInterval: 0.65, target: self, selector: #selector(trackFocus), userInfo: nil, repeats: true)
        focusTimer.tolerance = 0.1
        RunLoop.main.add(focusTimer, forMode: .common)
        self.focusTimer = focusTimer
        trackFocus()
        if PermissionsWindow.needsSetup {
            permissions.showWindow(nil)
        } else if store.appearance.presentation == .background {
            showSettings()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        palette.stop()
        snap.stop()
        hover.stop()
        keyboard.stop()
        focusTimer?.invalidate()
        focusTimer = nil
        engine.stopAnimations()
    }

    @objc private func trackFocus() { engine.recordFocusedWindow() }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        settings.importActionFiles(urls)
    }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? { makeMenu() }

    private func applyAppearance() {
        let appearance = store.appearance
        if !appearance.animateWindows { engine.stopAnimations() }
        statusItem.isVisible = appearance.presentation.showsMenuBar
        NSApp.mainMenu = applicationMenu()
        NSApp.setActivationPolicy(appearance.presentation.showsDock ? .regular : .accessory)
    }

    private func applicationMenu() -> NSMenu {
        let root = NSMenu()
        let app = NSMenuItem()
        let menu = NSMenu(title: "Zoomer")
        menu.addItem(commandItem("Settings…", #selector(showSettings), key: ","))
        menu.addItem(commandItem("Appearance…", #selector(showAppearance)))
        menu.addItem(commandItem("Import Actions…", #selector(showImport)))
        menu.addItem(commandItem("Permissions…", #selector(showPermissions)))
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit Zoomer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        app.submenu = menu
        root.addItem(app)
        let edit = NSMenuItem()
        let edits = NSMenu(title: "Edit")
        edits.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edits.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edits.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edits.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        edit.submenu = edits
        root.addItem(edit)
        return root
    }

    private func commandItem(_ title: String, _ selector: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: key)
        item.target = self
        return item
    }

    private func refreshMenu() { statusItem.menu = makeMenu() }

    func menuWillOpen(_ menu: NSMenu) {
        targetApplication = NSWorkspace.shared.frontmostApplication
        if targetApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier { targetApplication = nil }
    }

    private func makeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(item("Fill Screen", .fill))
        menu.addItem(item("Center", .center))
        menu.addItem(.separator())
        menu.addItem(item("Left Half", .zone(columns: 2, rows: 1, x: 0, y: 0)))
        menu.addItem(item("Right Half", .zone(columns: 2, rows: 1, x: 1, y: 0)))
        menu.addItem(item("Top Half", .zone(columns: 1, rows: 2, x: 0, y: 0)))
        menu.addItem(item("Bottom Half", .zone(columns: 1, rows: 2, x: 0, y: 1)))
        addSubmenu("Quarters", to: menu, items: [
            item("Top Left Quarter", .zone(columns: 2, rows: 2, x: 0, y: 0)),
            item("Top Right Quarter", .zone(columns: 2, rows: 2, x: 1, y: 0)),
            item("Bottom Left Quarter", .zone(columns: 2, rows: 2, x: 0, y: 1)),
            item("Bottom Right Quarter", .zone(columns: 2, rows: 2, x: 1, y: 1))
        ])
        addSubmenu("Move", to: menu, items: [
            item("Left", .move(dx: -40, dy: 0)), item("Right", .move(dx: 40, dy: 0)),
            item("Up", .move(dx: 0, dy: -40)), item("Down", .move(dx: 0, dy: 40))
        ])
        addSubmenu("Resize", to: menu, items: [
            item("Grow", .resize(factor: 1.10)), item("Shrink", .resize(factor: 0.90))
        ])
        menu.addItem(item("Revert", .revert))
        menu.addItem(item("Use Grid", .custom(CustomAction(.useGrid))))
        if !store.tree.roots.isEmpty {
            menu.addItem(.separator())
            addCustomActions(store.tree.roots, to: menu)
        }
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(commandItem("Import Actions…", #selector(showImport)))
        let permissionItem = NSMenuItem(title: "Permissions…", action: #selector(showPermissions), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)
        let quit = NSMenuItem(title: "Quit Zoomer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
    }

    private func addCustomActions(_ actions: [CustomAction], to menu: NSMenu,
                                  paletteSelect: ((CustomAction) -> Void)? = nil) {
        menu.autoenablesItems = false
        for action in actions {
            switch action.kind {
            case .menuSeparator:
                menu.addItem(.separator())
            case .menuHeader:
                let header = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)
            case .folder:
                let folder = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                let submenu = NSMenu(title: action.title)
                addCustomActions(action.children, to: submenu, paletteSelect: paletteSelect)
                folder.submenu = submenu
                folder.isEnabled = !action.children.isEmpty
                menu.addItem(folder)
            default:
                let entry: NSMenuItem
                if let paletteSelect, operation(for: action) != nil {
                    entry = NSMenuItem(title: action.title, action: #selector(runPaletteItem(_:)), keyEquivalent: "")
                    entry.target = self
                    entry.representedObject = PaletteMenuSelection(action: action, select: paletteSelect)
                } else if let operation = operation(for: action) {
                    entry = item(action.title, operation)
                } else {
                    entry = NSMenuItem(title: action.title, action: nil, keyEquivalent: "")
                    entry.isEnabled = false
                }
                entry.image = NSImage(systemSymbolName: action.kind.symbol, accessibilityDescription: nil)
                menu.addItem(entry)
            }
        }
    }

    private func operation(for action: CustomAction) -> Action? {
        switch action.configuration {
        case let .move(dx, dy): return .move(dx: CGFloat(dx), dy: CGFloat(dy))
        case let .resize(width, height): return .fixedSize(CGSize(width: width, height: height))
        case let .moveAndResize(region): return .region(region, targets: action.regionTargets ?? [])
        case let .moveToEdge(anchor): return .edge(anchor)
        case let .moveToDisplay(direction): return .display(direction)
        case .center: return .center
        case let .grow(percent): return .resize(factor: 1 + CGFloat(percent) / 100)
        case let .shrink(percent): return .resize(factor: 1 - CGFloat(percent) / 100)
        case .revert: return .revert
        case .toggleFullScreen: return .fullScreen
        case .useGrid: return .custom(action)
        case let .layout(layout): return layout.activeWindows.isEmpty ? nil : .custom(action)
        case .chain: return action.children.isEmpty ? nil : .custom(action)
        default: return nil
        }
    }

    private func addSubmenu(_ title: String, to menu: NSMenu, items: [NSMenuItem]) {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: title)
        for child in items { submenu.addItem(child) }
        parent.submenu = submenu
        menu.addItem(parent)
    }

    private func item(_ title: String, _ action: Action) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(run(_:)), keyEquivalent: "")
        item.target = self
        item.representedObject = action
        return item
    }

    @objc private func showSettings() { settings.showWindow(nil) }

    @objc private func showAppearance() { appearanceWindow.showWindow(nil) }

    @objc private func showImport() {
        showSettings()
        settings.showImportPanel()
    }

    @objc private func showPermissions() { permissions.showWindow(nil) }

    @objc private func runPaletteItem(_ sender: NSMenuItem) {
        guard let selection = sender.representedObject as? PaletteMenuSelection else { return }
        selection.select(selection.action)
    }

    private func runKeyboardCommand(_ command: KeyboardWindowCommand, on window: AXUIElement) {
        let action: Action
        switch command {
        case let .move(direction):
            let step = CGFloat(min(max(store.input.keyboard.moveStep, 4), 200))
            let direction = direction.alignment
            action = .move(dx: (direction.x - 0.5) * 2 * step, dy: (direction.y - 0.5) * 2 * step)
        case let .half(direction):
            switch direction {
            case .left: action = .zone(columns: 2, rows: 1, x: 0, y: 0)
            case .right: action = .zone(columns: 2, rows: 1, x: 1, y: 0)
            case .top: action = .zone(columns: 1, rows: 2, x: 0, y: 0)
            case .bottom: action = .zone(columns: 1, rows: 2, x: 0, y: 1)
            default: return
            }
        case let .edge(direction): action = .edge(direction)
        case .revert: action = .revert
        case .fill: action = .fill
        case .center: action = .center
        case .grid: action = .custom(CustomAction(.useGrid))
        }
        if case .move = command { run(action, on: window, animated: false) }
        else { run(action, on: window) }
    }

    private func runPaletteCommand(_ command: PaletteCommand, on window: AXUIElement) {
        if let region = command.region {
            run(.region(region), on: window)
            return
        }
        let action: Action
        switch command {
        case .center: action = .center
        case .grow: action = .resize(factor: 1.10)
        case .shrink: action = .resize(factor: 0.90)
        case .revert: action = .revert
        case .fullScreen: action = .fullScreen
        case .grid: action = .custom(CustomAction(.useGrid))
        default: return
        }
        run(action, on: window)
    }

    @objc private func run(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        run(action)
    }

    private func runSnapAction(_ action: CustomAction, for window: AXUIElement, from original: CGRect) {
        guard let operation = operation(for: action) else { return }
        if case .custom = operation {
            execute(action, on: window, previousFrame: original) { [weak self] succeeded in
                if succeeded, action.kind != .layout { self?.snap.recordSnap(window, from: original) }
            }
        } else {
            run(operation, on: window, previousFrame: original) { [weak self] succeeded in
                guard succeeded else { return }
                switch operation {
                case .revert, .fullScreen: break
                default: self?.snap.recordSnap(window, from: original)
                }
            }
        }
    }

    @discardableResult
    private func run(_ action: Action, on hoveredWindow: AXUIElement? = nil, previousFrame: CGRect? = nil,
                     animated: Bool = true, complete: @escaping (Bool) -> Void = { _ in }) -> Bool {
        do {
            let allowFullScreen: Bool
            if case .fullScreen = action { allowFullScreen = true } else { allowFullScreen = false }
            let window: AXUIElement
            if let hoveredWindow {
                window = hoveredWindow
            } else if NSApp.isActive, let recent = engine.recentExternalWindow {
                window = recent
            } else {
                window = try engine.frontmostWindow(in: targetApplication, allowFullScreen: allowFullScreen)
            }
            switch action {
            case .revert:
                try engine.revert(window)
            case .fullScreen:
                try engine.toggleFullScreen(window)
            case let .custom(action):
                execute(action, on: window, previousFrame: previousFrame, complete: complete)
                return true
            default:
                let current = try engine.frame(of: window)
                let display = try engine.display(for: current)
                guard let target = try placement(for: action, current: current, display: display) else {
                    complete(false)
                    return false
                }
                place(target, on: window, previousFrame: previousFrame, animated: animated, complete: complete)
                return true
            }
            complete(true)
            return true
        } catch {
            showWindowActionError(error)
            complete(false)
            return false
        }
    }

    private func place(_ target: SnapDropTarget, on window: AXUIElement, previousFrame: CGRect? = nil,
                       animated: Bool = true, complete: @escaping (Bool) -> Void = { _ in }) {
        do {
            if animated, store.appearance.animateWindows, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                try engine.animate(target.frame, for: window, inside: target.bounds, previousFrame: previousFrame) {
                    [weak self] result in
                    switch result {
                    case let .success(placed): complete(placed)
                    case let .failure(error): self?.showWindowActionError(error); complete(false)
                    }
                }
            } else {
                try engine.setFrame(target.frame, for: window, inside: target.bounds, previousFrame: previousFrame)
                complete(true)
            }
        } catch {
            showWindowActionError(error)
            complete(false)
        }
    }

    private func execute(_ action: CustomAction, on window: AXUIElement, previousFrame: CGRect? = nil,
                         complete: @escaping (Bool) -> Void) {
        do {
            switch action.configuration {
            case let .useGrid(landscape, portrait):
                let display = try engine.display(for: engine.frame(of: window))
                keyboard.close()
                palette.selectGrid(on: display.id, landscape: landscape, portrait: portrait, onCancel: { complete(false) }) {
                    [weak self] target in
                    guard let self else { complete(false); return }
                    self.place(target, on: window, previousFrame: previousFrame, complete: complete)
                }
            case let .layout(layout):
                let active = (try? engine.frontmostWindow()) ?? window
                try engine.restoreLayout(layout, active: active)
                complete(true)
            case let .chain(mode, scope):
                try runChain(action, mode: mode, scope: scope, on: window, previousFrame: previousFrame, complete: complete)
            default:
                guard let primitive = operation(for: action) else { complete(false); return }
                run(primitive, on: window, previousFrame: previousFrame, complete: complete)
            }
        } catch {
            showWindowActionError(error)
            complete(false)
        }
    }

    private func runChain(_ chain: CustomAction, mode: ChainMode, scope: ChainScope, on window: AXUIElement,
                          previousFrame: CGRect?, complete: @escaping (Bool) -> Void) throws {
        if mode == .loop {
            let actions = chain.children.filter { operation(for: $0) != nil }
            guard !actions.isEmpty else { throw WindowEngineError.emptyChain }
            let ids = actions.map(\.id)
            guard let (key, index) = chainProgress.begin(chain: chain.id, window: window, scope: scope, actions: ids)
            else { complete(false); return }
            execute(actions[index], on: window, previousFrame: previousFrame) { [weak self] succeeded in
                self?.chainProgress.end(key, index: index, actions: ids, succeeded: succeeded)
                complete(succeeded)
            }
        } else {
            let segments = CombinedChain.segments(for: chain.children)
            guard !segments.isEmpty else { throw WindowEngineError.emptyChain }
            guard combinedChains.insert(chain.id).inserted else { complete(false); return }
            runSegments(segments[...], on: window, previousFrame: previousFrame) { [weak self] succeeded in
                self?.combinedChains.remove(chain.id)
                complete(succeeded)
            }
        }
    }

    private func runSegments(_ segments: ArraySlice<CombinedChain.Segment>, on window: AXUIElement,
                             previousFrame: CGRect?, complete: @escaping (Bool) -> Void) {
        guard let segment = segments.first else { complete(true); return }
        let next: (Bool) -> Void = { [weak self] succeeded in
            guard succeeded, let self else { complete(false); return }
            self.runSegments(segments.dropFirst(), on: window, previousFrame: nil, complete: complete)
        }
        switch segment {
        case let .standalone(action):
            execute(action, on: window, previousFrame: previousFrame, complete: next)
        case let .placement(actions):
            do {
                var frame = try engine.frame(of: window)
                var result: SnapDropTarget?
                for action in actions {
                    guard let operation = operation(for: action) else { continue }
                    let display = try engine.display(for: frame)
                    if let destination = try placement(for: operation, current: frame, display: display) {
                        frame = destination.frame
                        result = destination
                    }
                }
                if let result {
                    place(result, on: window, previousFrame: previousFrame, complete: next)
                } else {
                    next(true)
                }
            } catch {
                showWindowActionError(error)
                next(false)
            }
        }
    }

    private func showWindowActionError(_ error: Error) {
        if let error = error as? WindowEngineError, case .permission = error {
            showPermissions()
            return
        }
        let alert = NSAlert()
        alert.messageText = "Window action unavailable"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }

    private func placement(for action: Action, current: CGRect, display: WindowDisplay) throws -> SnapDropTarget? {
        var bounds = display.visibleFrame
        let destination: CGRect
        switch action {
        case .revert, .fullScreen, .custom:
            return nil
        case .fill:
            destination = bounds
        case .center:
            destination = CGRect(x: bounds.midX - current.width / 2, y: bounds.midY - current.height / 2,
                                 width: current.width, height: current.height)
        case let .zone(columns, rows, x, y):
            destination = WindowGeometry.zone(in: bounds, columns: columns, rows: rows, x: x, y: y)
        case let .move(dx, dy):
            destination = current.offsetBy(dx: dx, dy: dy)
        case let .fixedSize(size):
            destination = CGRect(origin: current.origin, size: CGSize(
                width: min(size.width, bounds.width), height: min(size.height, bounds.height)
            ))
        case let .region(region, targets):
            let selected = targets.first { $0.id == display.id }?.region ?? region
            destination = WindowGeometry.resolve(selected, in: bounds)
        case let .edge(anchor):
            let alignment = anchor.alignment
            destination = CGRect(
                x: bounds.minX + (bounds.width - current.width) * alignment.x,
                y: bounds.minY + (bounds.height - current.height) * alignment.y,
                width: current.width, height: current.height
            )
        case let .display(direction):
            bounds = try engine.adjacentDisplay(to: display, toward: direction).visibleFrame
            destination = CGRect(
                x: bounds.minX + current.minX - display.visibleFrame.minX,
                y: bounds.minY + current.minY - display.visibleFrame.minY,
                width: min(current.width, bounds.width), height: min(current.height, bounds.height)
            )
        case let .resize(factor):
            destination = CGRect(origin: current.origin, size: CGSize(
                width: min(bounds.width, (current.width * factor).rounded()),
                height: min(bounds.height, (current.height * factor).rounded())
            ))
        }
        return SnapDropTarget(frame: WindowGeometry.fit(destination, in: bounds), bounds: bounds)
    }
}
