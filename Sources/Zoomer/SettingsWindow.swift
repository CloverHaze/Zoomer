import AppKit
import SwiftUI

private final class SettingsRow: NSTableRowView {
    override func drawSelection(in dirtyRect: NSRect) {
        let color = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.43, green: 0.28, blue: 0.42, alpha: isEmphasized ? 0.95 : 0.65)
            : NSColor(srgbRed: 0.83, green: 0.69, blue: 0.78, alpha: isEmphasized ? 0.92 : 0.58)
        color.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

private final class SidebarTint: NSView {
    override var allowsVibrancy: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let pink = dark ? NSColor(srgbRed: 0.27, green: 0.15, blue: 0.23, alpha: 0.72)
            : NSColor(srgbRed: 1, green: 0.86, blue: 0.88, alpha: 0.66)
        let lavender = dark ? NSColor(srgbRed: 0.20, green: 0.16, blue: 0.33, alpha: 0.76)
            : NSColor(srgbRed: 0.89, green: 0.83, blue: 0.98, alpha: 0.78)
        NSGradient(starting: pink, ending: lavender)?.draw(in: bounds, angle: -85)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}

@MainActor
final class SettingsWindow: NSWindowController, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
    private enum Page: String, CaseIterable {
        case palette = "Palette", hover = "Hover", snap = "Snap", keyboard = "Keyboard"

        var symbol: String {
            switch self {
            case .palette: return "circle.lefthalf.filled"
            case .hover: return "cursorarrow"
            case .snap: return "rectangle.inset.filled"
            case .keyboard: return "keyboard"
            }
        }

    }

    private final class Node: NSObject {
        enum Content { case page(Page), group, action(UUID) }
        let content: Content

        init(_ content: Content) { self.content = content }
    }

    private static let dragType = NSPasteboard.PasteboardType("com.zoomer.windowmanager.local-action")
    private let outline = NSOutlineView()
    private let detail = NSView()
    private let store: ActionStore
    private let group = Node(.group)
    private let pages = Page.allCases.map { Node(.page($0)) }
    private var nodes: [UUID: Node] = [:]
    private var expanded: Set<UUID> = []
    private var reloading = false
    private var hosted: NSView?
    var onPermissions: (() -> Void)?
    var onActionsChanged: (() -> Void)?
    var onPaletteChanged: (() -> Void)?
    var onSnapChanged: (() -> Void)?
    var onInputChanged: (() -> Void)?
    var captureWindows: (() throws -> [SavedWindow])?
    var captureWindowSize: (() throws -> CGSize)?

    init(store: ActionStore) {
        self.store = store
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 560),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Zoomer Settings"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 650, height: 440)
        super.init(window: window)
        configureWindow(window)
        reload(selecting: nil)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }

    private func configureWindow(_ window: NSWindow) {
        let root = NSView()
        let sidebar = NSVisualEffectView()
        sidebar.material = .sidebar
        sidebar.blendingMode = .behindWindow
        sidebar.state = .followsWindowActiveState
        let tint = SidebarTint()
        let scroll = NSScrollView()
        let divider = NSBox()
        divider.boxType = .separator
        let add = toolbarButton("plus", label: "Add Action", selector: #selector(addMenu(_:)))
        add.title = "⌄"
        add.imagePosition = .imageLeading
        add.font = .systemFont(ofSize: 11, weight: .medium)
        let help = toolbarButton("questionmark.circle", label: "Settings Help", selector: #selector(showHelp))
        let gear = toolbarButton("gearshape", label: "Settings Options", selector: #selector(showOptions(_:)))
        let toolbar = NSStackView(views: [help, gear])
        toolbar.spacing = 12
        window.contentView = root
        [sidebar, divider, detail, toolbar].forEach { root.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }
        [tint, scroll, add].forEach { sidebar.addSubview($0); $0.translatesAutoresizingMaskIntoConstraints = false }

        outline.style = .sourceList
        outline.selectionHighlightStyle = .regular
        outline.headerView = nil
        outline.backgroundColor = .clear
        outline.rowHeight = 24
        outline.intercellSpacing = NSSize(width: 0, height: 1)
        outline.indentationPerLevel = 14
        outline.floatsGroupRows = false
        outline.allowsEmptySelection = true
        outline.setAccessibilityLabel("Settings Sidebar")
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Actions"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.registerForDraggedTypes([Self.dragType])
        outline.setDraggingSourceOperationMask(.move, forLocal: true)
        let context = NSMenu()
        context.delegate = self
        outline.menu = context
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = outline

        NSLayoutConstraint.activate([
            sidebar.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            sidebar.topAnchor.constraint(equalTo: root.topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            sidebar.widthAnchor.constraint(equalToConstant: 236),
            tint.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
            tint.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            tint.topAnchor.constraint(equalTo: sidebar.topAnchor),
            tint.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor),
            add.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -12),
            add.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 8),
            add.widthAnchor.constraint(equalToConstant: 27),
            add.heightAnchor.constraint(equalToConstant: 22),
            scroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -6),
            scroll.topAnchor.constraint(equalTo: add.bottomAnchor, constant: 9),
            scroll.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -6),
            divider.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor),
            divider.topAnchor.constraint(equalTo: root.topAnchor),
            divider.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            toolbar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -15),
            toolbar.topAnchor.constraint(equalTo: root.topAnchor, constant: 9),
            toolbar.heightAnchor.constraint(equalToConstant: 22),
            detail.leadingAnchor.constraint(equalTo: divider.trailingAnchor),
            detail.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            detail.topAnchor.constraint(equalTo: toolbar.bottomAnchor, constant: 8),
            detail.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
    }

    private func toolbarButton(_ symbol: String, label: String, selector: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: label) ?? NSImage(),
                              target: self, action: selector)
        button.isBordered = false
        button.toolTip = label
        button.setAccessibilityLabel(label)
        return button
    }

    private func node(for id: UUID) -> Node {
        if let node = nodes[id] { return node }
        let node = Node(.action(id))
        nodes[id] = node
        return node
    }

    private func children(of item: Any?) -> [Node] {
        guard let node = item as? Node else { return pages + [group] }
        switch node.content {
        case .group: return store.tree.roots.map { self.node(for: $0.id) }
        case let .action(id): return (store.tree.action(id)?.children ?? []).map { self.node(for: $0.id) }
        case .page: return []
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int { children(of: item).count }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        children(of: item)[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? Node else { return false }
        switch node.content {
        case .group: return !store.tree.roots.isEmpty
        case let .action(id): return store.tree.action(id)?.children.isEmpty == false
        case .page: return false
        }
    }

    func outlineView(_ outlineView: NSOutlineView, shouldCollapseItem item: Any) -> Bool {
        (item as? Node) !== group
    }

    func outlineView(_ outlineView: NSOutlineView, isGroupItem item: Any) -> Bool { (item as? Node) === group }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? { SettingsRow() }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? Node else { return nil }
        let title: String
        let symbol: String?
        let color: NSColor
        var palette = false
        switch node.content {
        case let .page(page):
            title = page.rawValue
            symbol = page.symbol
            color = page == .keyboard ? .secondaryLabelColor : .controlAccentColor
            palette = page == .palette
        case .group:
            title = "Custom"
            symbol = nil
            color = .secondaryLabelColor
        case let .action(id):
            guard let action = store.tree.action(id) else { return nil }
            title = action.title
            symbol = action.kind.symbol
            color = .controlAccentColor
        }

        let cell = NSTableCellView()
        let label = NSTextField(labelWithString: title)
        label.font = node === group ? .systemFont(ofSize: 11, weight: .semibold) : .systemFont(ofSize: 13)
        label.textColor = node === group ? .secondaryLabelColor : .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let row = NSStackView()
        row.orientation = .horizontal
        row.alignment = .centerY
        row.spacing = 7
        if let symbol {
            let image = NSImageView()
            image.image = palette ? Self.paletteSymbol : NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
            image.contentTintColor = palette ? nil : color
            image.imageScaling = .scaleProportionallyDown
            image.widthAnchor.constraint(equalToConstant: 19).isActive = true
            image.heightAnchor.constraint(equalToConstant: 16).isActive = true
            row.addArrangedSubview(image)
        }
        row.addArrangedSubview(label)
        cell.textField = label
        cell.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
            row.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -5),
            row.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
        ])
        return cell
    }

    private static let paletteSymbol = NSImage(size: NSSize(width: 19, height: 14), flipped: false) { _ in
        for (index, color) in [NSColor.systemRed, .systemYellow, .systemGreen].enumerated() {
            color.setFill()
            NSBezierPath(ovalIn: NSRect(x: CGFloat(index) * 6, y: 3.5, width: 7, height: 7)).fill()
        }
        return true
    }

    func outlineViewSelectionDidChange(_ notification: Notification) {
        if !reloading { showSelection() }
    }

    func outlineViewItemDidExpand(_ notification: Notification) {
        if let node = notification.userInfo?["NSObject"] as? Node, case let .action(id) = node.content {
            expanded.insert(id)
        }
    }

    func outlineViewItemDidCollapse(_ notification: Notification) {
        if !reloading, let node = notification.userInfo?["NSObject"] as? Node, case let .action(id) = node.content {
            expanded.remove(id)
        }
    }

    private var selectedNode: Node? {
        outline.selectedRow < 0 ? nil : outline.item(atRow: outline.selectedRow) as? Node
    }

    private func showSelection(rename: Bool = false) {
        if let node = selectedNode {
            switch node.content {
            case let .action(id):
                if let action = store.tree.action(id) {
                    show(ActionEditor(action: action, renameOnAppear: rename, captureWindows: captureWindows,
                                      captureWindowSize: captureWindowSize) { [weak self] draft in
                        guard let self else { return }
                        var updated = draft
                        guard let current = self.store.tree.action(draft.id) else { throw ActionStoreError.invalidTree }
                        updated.children = current.children
                        try self.store.edit { try $0.replace(updated) }
                        let row = self.outline.row(forItem: node)
                        if row >= 0 {
                            self.outline.reloadData(forRowIndexes: IndexSet(integer: row), columnIndexes: IndexSet(integer: 0))
                        }
                        self.onActionsChanged?()
                    })
                    return
                }
            case .page(.palette):
                show(PaletteEditor(state: PaletteEditor.State(store: store, onChange: { [weak self] in
                    self?.onPaletteChanged?()
                })))
                return
            case .page(.snap):
                show(SnapEditor(state: SnapEditor.State(store: store, onChange: { [weak self] in
                    self?.onSnapChanged?()
                })))
                return
            case let .page(page):
                show(InputEditor(page: page == .hover ? .hover : .keyboard,
                                 state: InputEditor.State(store: store, onChange: { [weak self] in
                                     self?.onInputChanged?()
                                 })))
                return
            case .group:
                break
            }
        }
        show(message(title: "Custom Actions", body: store.loadError?.localizedDescription
                     ?? (store.tree.roots.isEmpty ? "Use + to add your first action." : "Choose an action to edit it.")))
    }

    private func message(title: String, body: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            Text(body).foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func show<Content: View>(_ content: Content) {
        hosted?.removeFromSuperview()
        let view = NSHostingView(rootView: content)
        detail.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: detail.topAnchor),
            view.leadingAnchor.constraint(equalTo: detail.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: detail.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: detail.bottomAnchor)
        ])
        hosted = view
    }

    private func reload(selecting id: UUID?, reveal parent: UUID? = nil) {
        if let parent { expanded.insert(parent) }
        let chosen = id.map(node(for:)) ?? group
        reloading = true
        outline.reloadData()
        outline.expandItem(group)
        for id in Array(expanded) where store.tree.action(id) != nil {
            outline.expandItem(node(for: id))
        }
        if let id { revealAncestors(of: id) }
        let row = outline.row(forItem: chosen)
        if row >= 0 {
            outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            outline.scrollRowToVisible(row)
        }
        reloading = false
        showSelection()
    }

    private func revealAncestors(of id: UUID) {
        guard let parent = store.tree.location(of: id)?.parent else { return }
        revealAncestors(of: parent)
        outline.expandItem(node(for: parent))
    }

    private func actionMenu(parent: UUID?) -> NSMenu {
        let menu = NSMenu()
        for kind in ActionKind.allCases {
            if [.folder, .menuHeader].contains(kind) { menu.addItem(.separator()) }
            let item = NSMenuItem(title: kind.title, action: #selector(addAction(_:)), keyEquivalent: "")
            item.target = self
            item.image = NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil)
            item.representedObject = Addition(kind: kind, parent: parent)
            menu.addItem(item)
        }
        let examples = NSMenu(title: "Example Chains")
        for preset in ChainPreset.allCases {
            let item = NSMenuItem(title: preset.rawValue, action: #selector(addAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = Addition(kind: .chain, parent: parent, preset: preset)
            examples.addItem(item)
        }
        let branch = NSMenuItem(title: "Example Chains", action: nil, keyEquivalent: "")
        branch.submenu = examples
        menu.addItem(.separator())
        menu.addItem(branch)
        return menu
    }

    private struct Addition {
        let kind: ActionKind
        let parent: UUID?
        var preset: ChainPreset?
    }

    @objc private func addMenu(_ sender: NSButton) {
        var parent: UUID?
        if let selectedNode, case let .action(id) = selectedNode.content {
            parent = store.tree.action(id)?.kind.acceptsChildren == true ? id : store.tree.location(of: id)?.parent
        }
        actionMenu(parent: parent).popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    @objc private func addAction(_ sender: NSMenuItem) {
        guard let addition = sender.representedObject as? Addition else { return }
        edit {
            let action = addition.preset?.makeAction() ?? CustomAction(addition.kind)
            try store.edit { try $0.add(action, to: addition.parent) }
            reload(selecting: action.id, reveal: addition.parent)
            onActionsChanged?()
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard outline.clickedRow >= 0, let node = outline.item(atRow: outline.clickedRow) as? Node else { return }
        switch node.content {
        case let .action(id):
            guard let action = store.tree.action(id), let location = store.tree.location(of: id) else { return }
            if action.kind != .menuSeparator { menu.addItem(contextItem("Rename…", #selector(renameAction(_:)), id)) }
            menu.addItem(contextItem("Duplicate", #selector(duplicateAction(_:)), id))
            menu.addItem(contextItem("Wrap in Folder", #selector(wrapAction(_:)), id))
            if location.parent != nil { menu.addItem(contextItem("Move Up One Level", #selector(extractAction(_:)), id)) }
            menu.addItem(.separator())
            menu.addItem(contextItem("Delete", #selector(deleteAction(_:)), id))
            menu.addItem(.separator())
            let new = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
            new.submenu = actionMenu(parent: action.kind.acceptsChildren ? id : location.parent)
            menu.addItem(new)
        case .group:
            let new = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
            new.submenu = actionMenu(parent: nil)
            menu.addItem(new)
        case .page:
            break
        }
    }

    private func contextItem(_ title: String, _ selector: Selector, _ id: UUID) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = id
        return item
    }

    @objc private func renameAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        let row = outline.row(forItem: node(for: id))
        guard row >= 0 else { return }
        outline.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        showSelection(rename: true)
    }

    @objc private func duplicateAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID,
              let action = store.tree.action(id), let location = store.tree.location(of: id) else { return }
        edit {
            var copy = action.duplicated()
            if copy.kind != .menuSeparator { copy.name += " Copy" }
            try store.edit { try $0.add(copy, to: location.parent, at: location.index + 1) }
            reload(selecting: copy.id)
            onActionsChanged?()
        }
    }

    @objc private func wrapAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let location = store.tree.location(of: id) else { return }
        edit {
            var folder = CustomAction(.folder)
            try store.edit { tree in
                folder.children = [try tree.remove(id)]
                try tree.add(folder, to: location.parent, at: location.index)
            }
            reload(selecting: folder.id)
            outline.expandItem(node(for: folder.id))
            onActionsChanged?()
        }
    }

    @objc private func extractAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let parent = store.tree.location(of: id)?.parent,
              let parentLocation = store.tree.location(of: parent) else { return }
        edit {
            try store.edit { try $0.move(id, to: parentLocation.parent, at: parentLocation.index + 1) }
            reload(selecting: id)
            onActionsChanged?()
        }
    }

    @objc private func deleteAction(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let action = store.tree.action(id),
              let location = store.tree.location(of: id) else { return }
        let alert = NSAlert()
        alert.messageText = "Delete “\(action.title)”?"
        if !action.children.isEmpty { alert.informativeText = "This will also delete the actions inside it." }
        alert.addButton(withTitle: "Cancel")
        alert.addButton(withTitle: "Delete").hasDestructiveAction = true
        guard let window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertSecondButtonReturn else { return }
            self.edit {
                try self.store.edit { try $0.remove(id) }
                self.reload(selecting: location.parent)
                self.onActionsChanged?()
            }
        }
    }

    func outlineView(_ outlineView: NSOutlineView, pasteboardWriterForItem item: Any) -> NSPasteboardWriting? {
        guard let node = item as? Node, case let .action(id) = node.content else { return nil }
        let writer = NSPasteboardItem()
        writer.setString(id.uuidString, forType: Self.dragType)
        return writer
    }

    private func drop(_ info: NSDraggingInfo, on item: Any?, index: Int) -> (UUID, UUID?, Int?)? {
        guard (info.draggingSource as? NSOutlineView) === outline,
              let value = info.draggingPasteboard.string(forType: Self.dragType), let id = UUID(uuidString: value),
              let node = item as? Node else { return nil }
        let parent: UUID?
        switch node.content {
        case .group: parent = nil
        case let .action(id): parent = id
        case .page: return nil
        }
        guard store.tree.canMove(id, to: parent) else { return nil }
        return (id, parent, index == NSOutlineViewDropOnItemIndex ? nil : index)
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        if item == nil, index >= pages.count, drop(info, on: group, index: NSOutlineViewDropOnItemIndex) != nil {
            outlineView.setDropItem(group, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return .move
        }
        return drop(info, on: item, index: index) == nil ? [] : .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo,
                     item: Any?, childIndex index: Int) -> Bool {
        guard let (id, parent, position) = drop(info, on: item, index: index) else { return false }
        return edit {
            try store.edit { try $0.move(id, to: parent, at: position) }
            reload(selecting: id, reveal: parent)
            onActionsChanged?()
        }
    }

    @discardableResult
    private func edit(_ change: () throws -> Void) -> Bool {
        do {
            try change()
            return true
        } catch {
            let alert = NSAlert(error: error)
            if let window { alert.beginSheetModal(for: window) }
            return false
        }
    }

    @objc private func showHelp() {
        let alert = NSAlert()
        alert.messageText = "Organize Custom Actions"
        alert.informativeText = "Use + to add an action. Drag rows to reorder them or drop them onto a folder or chain. To move an action back to the top level, drop it on Custom. Control-click a row for more options."
        if let window { alert.beginSheetModal(for: window) }
    }

    @objc private func showOptions(_ sender: NSButton) {
        let menu = NSMenu()
        let item = NSMenuItem(title: "Permissions…", action: #selector(openPermissions), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    @objc private func openPermissions() { onPermissions?() }
}
