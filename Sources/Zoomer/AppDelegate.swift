import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private enum Action {
        case fill, center, revert
        case zone(columns: Int, rows: Int, x: Int, y: Int)
        case move(dx: CGFloat, dy: CGFloat)
        case resize(factor: CGFloat)
    }

    private let engine = WindowEngine()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var permissions = PermissionsWindow()
    private var targetApplication: NSRunningApplication?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem.button?.image = NSImage(systemSymbolName: "rectangle.split.2x1", accessibilityDescription: "Zoomer")
        statusItem.button?.image?.isTemplate = true
        statusItem.button?.toolTip = "Zoomer"
        statusItem.menu = makeMenu()
        if PermissionsWindow.needsSetup { permissions.showWindow(nil) }
    }

    func menuWillOpen(_ menu: NSMenu) {
        targetApplication = NSWorkspace.shared.frontmostApplication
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
        menu.addItem(.separator())
        let permissionItem = NSMenuItem(title: "Permissions…", action: #selector(showPermissions), keyEquivalent: "")
        permissionItem.target = self
        menu.addItem(permissionItem)
        let quit = NSMenuItem(title: "Quit Zoomer", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)
        return menu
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

    @objc private func showPermissions() { permissions.showWindow(nil) }

    @objc private func run(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        do {
            let window = try engine.frontmostWindow(in: targetApplication)
            let current = try engine.frame(of: window)
            let bounds = try engine.display(for: current).visibleFrame
            let destination: CGRect
            switch action {
            case .revert:
                try engine.revert(window)
                return
            case .fill:
                destination = bounds
            case .center:
                destination = CGRect(x: bounds.midX - current.width / 2, y: bounds.midY - current.height / 2,
                                     width: current.width, height: current.height)
            case let .zone(columns, rows, x, y):
                destination = WindowGeometry.zone(in: bounds, columns: columns, rows: rows, x: x, y: y)
            case let .move(dx, dy):
                destination = current.offsetBy(dx: dx, dy: dy)
            case let .resize(factor):
                destination = CGRect(origin: current.origin, size: CGSize(
                    width: min(bounds.width, (current.width * factor).rounded()),
                    height: min(bounds.height, (current.height * factor).rounded())
                ))
            }
            try engine.setFrame(WindowGeometry.fit(destination, in: bounds), for: window, inside: bounds)
        } catch WindowEngineError.permission {
            showPermissions()
        } catch {
            let alert = NSAlert()
            alert.messageText = "Window action unavailable"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}
