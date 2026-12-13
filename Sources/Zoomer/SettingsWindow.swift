import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class SettingsRow: NSTableRowView {
    override var isSelected: Bool { didSet { needsDisplay = true } }
    override var isEmphasized: Bool { didSet { needsDisplay = true } }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard isSelected else { return }
        let color = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 0.43, green: 0.28, blue: 0.42, alpha: isEmphasized ? 0.95 : 0.65)
            : NSColor(srgbRed: 0.83, green: 0.69, blue: 0.78, alpha: isEmphasized ? 0.92 : 0.58)
        color.setFill()
        NSBezierPath(roundedRect: bounds.insetBy(dx: 4, dy: 1), xRadius: 6, yRadius: 6).fill()
    }
}

private final class SettingsOutline: NSOutlineView {
    var copySelection: (() -> Bool)?
    var pasteSelection: (() -> Bool)?

    @objc func copy(_ sender: Any?) { _ = copySelection?() }
    @objc func paste(_ sender: Any?) { _ = pasteSelection?() }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).intersection([.command, .shift, .option, .control])
        if window?.firstResponder === self, flags == .command {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": if copySelection?() == true { return true }
            case "v": if pasteSelection?() == true { return true }
            default: break
            }
        }
        return super.performKeyEquivalent(with: event)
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
    private static let archiveType = NSPasteboard.PasteboardType(ActionArchive.typeIdentifier)
    private static let fileType = UTType(exportedAs: ActionArchive.typeIdentifier, conformingTo: .json)
    private let outline = SettingsOutline()
    private let detail = NSView()
    private let store: ActionStore
    private let group = Node(.group)
    private let pages = Page.allCases.map { Node(.page($0)) }
    private var nodes: [UUID: Node] = [:]
    private var expanded: Set<UUID> = []
    private var reloading = false
    private var hosted: NSView?
    var onPermissions: (() -> Void)?
    var onShowAppearance: (() -> Void)?
    var onAppearanceChanged: (() -> Void)?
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

        outline.style = .plain
        outline.selectionHighlightStyle = .none
        outline.headerView = nil
        outline.backgroundColor = .clear
        outline.rowHeight = 24
        outline.intercellSpacing = NSSize(width: 0, height: 1)
        outline.indentationPerLevel = 14
        outline.floatsGroupRows = false
        outline.allowsEmptySelection = true
        outline.allowsMultipleSelection = true
        outline.copySelection = { [weak self] in
            guard let self else { return false }
            return self.copy(ids: self.selectedIDs)
        }
        outline.pasteSelection = { [weak self] in
            guard let self else { return false }
            return self.paste(into: self.insertionParent)
        }
        outline.setAccessibilityLabel("Settings Sidebar")
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("Actions"))
        column.resizingMask = .autoresizingMask
        outline.addTableColumn(column)
        outline.outlineTableColumn = column
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.dataSource = self
        outline.delegate = self
        outline.registerForDraggedTypes([Self.dragType, .fileURL, Self.archiveType])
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

    private var selectedIDs: Set<UUID> {
        Set(outline.selectedRowIndexes.compactMap { row in
            guard let node = outline.item(atRow: row) as? Node, case let .action(id) = node.content else { return nil }
            return id
        })
    }

    private var insertionParent: UUID? {
        guard let node = selectedNode, case let .action(id) = node.content else { return nil }
        return store.tree.action(id)?.kind.acceptsChildren == true ? id : store.tree.location(of: id)?.parent
    }

    private func showSelection(rename: Bool = false) {
        let selected = store.tree.selectedActions(selectedIDs)
        if selected.count > 1 {
            show(message(title: "\(selected.count) Actions Selected", body: "Control-click the selection to copy, export, or organize the actions."))
            return
        }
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
        menu.addItem(deletedMenu())
        return menu
    }

    private func deletedMenu() -> NSMenuItem {
        let branch = NSMenuItem(title: "Recently Deleted", action: nil, keyEquivalent: "")
        let menu = NSMenu(title: branch.title)
        for deletion in store.recentlyDeleted {
            let entry = contextItem(deletion.action.title, #selector(restoreDeleted(_:)), deletion.id)
            entry.image = NSImage(systemSymbolName: deletion.action.kind.symbol, accessibilityDescription: nil)
            menu.addItem(entry)
        }
        if menu.items.isEmpty {
            let empty = NSMenuItem(title: "No Recently Deleted Actions", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        branch.submenu = menu
        return branch
    }

    private struct Addition {
        let kind: ActionKind
        let parent: UUID?
        var preset: ChainPreset?
    }

    @objc private func addMenu(_ sender: NSButton) {
        actionMenu(parent: insertionParent).popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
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
        let row = outline.clickedRow
        let node: Node? = row < 0 ? nil : outline.item(atRow: row) as? Node
        var parent: UUID?
        if let node, case let .action(id) = node.content,
           let action = store.tree.action(id), let location = store.tree.location(of: id) {
            let ids: Set<UUID> = selectedIDs.contains(id) ? selectedIDs : [id]
            let single = ids.count == 1
            parent = single && action.kind.acceptsChildren ? id : location.parent
            if single && action.kind != .menuSeparator {
                menu.addItem(contextItem("Rename…", #selector(renameAction(_:)), id))
            }
            menu.addItem(transferItem("Duplicate", #selector(duplicateAction(_:)), ids))
            menu.addItem(transferItem("Wrap in Folder", #selector(wrapAction(_:)), ids))
            menu.addItem(transferItem("Copy", #selector(copyActions(_:)), ids))
            menu.addItem(transferItem("Export…", #selector(exportActions(_:)), ids))
            menu.addItem(.separator())
            menu.addItem(transferItem("Delete", #selector(deleteAction(_:)), ids))
            menu.addItem(.separator())
            if single, let outer = location.parent {
                let extract = NSMenuItem(title: "Extract", action: nil, keyEquivalent: "")
                let options = NSMenu(title: extract.title)
                options.addItem(contextItem("Move Up One Level", #selector(extractAction(_:)), id))
                if store.tree.location(of: outer)?.parent != nil {
                    options.addItem(contextItem("Move to Top Level", #selector(extractToRoot(_:)), id))
                }
                extract.submenu = options
                menu.addItem(extract)
            }
        }
        if pasteboardData() != nil {
            let paste = NSMenuItem(title: "Paste", action: #selector(pasteActions(_:)), keyEquivalent: "")
            paste.target = self
            paste.representedObject = parent
            menu.addItem(paste)
        }
        let new = NSMenuItem(title: "New", action: nil, keyEquivalent: "")
        new.submenu = actionMenu(parent: parent)
        menu.addItem(new)
        if !store.recentlyDeleted.isEmpty { menu.addItem(deletedMenu()) }
    }

    private func transferItem(_ title: String, _ selector: Selector, _ ids: Set<UUID>) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: selector, keyEquivalent: "")
        item.target = self
        item.representedObject = ids
        return item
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
        guard let ids = sender.representedObject as? Set<UUID> else { return }
        edit {
            let actions = store.tree.selectedActions(ids)
            let selection = try store.edit { tree in
                try actions.map { action -> UUID in
                    guard let location = tree.location(of: action.id) else { throw ArchiveError.unavailable }
                    var copy = action.duplicated()
                    if copy.kind != .menuSeparator { copy.name += " Copy" }
                    try tree.add(copy, to: location.parent, at: location.index + 1)
                    return copy.id
                }
            }
            reload(selecting: selection.first)
            onActionsChanged?()
        }
    }

    @objc private func wrapAction(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? Set<UUID> else { return }
        let actions = store.tree.selectedActions(ids)
        guard let first = actions.first, let location = store.tree.location(of: first.id) else { return }
        edit {
            var folder = CustomAction(.folder)
            try store.edit { tree in
                folder.children = try actions.map { try tree.remove($0.id) }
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

    @objc private func extractToRoot(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        edit {
            try store.edit { try $0.move(id, to: nil, at: nil) }
            reload(selecting: id)
            onActionsChanged?()
        }
    }

    @objc private func deleteAction(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? Set<UUID> else { return }
        let actions = store.tree.selectedActions(ids)
        guard let first = actions.first else { return }
        let parent = store.tree.location(of: first.id)?.parent
        edit {
            try store.deleteActions(ids)
            reload(selecting: parent)
            onActionsChanged?()
        }
    }

    @objc private func restoreDeleted(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        edit {
            try store.restoreDeleted(id)
            reload(selecting: id)
            onActionsChanged?()
        }
    }

    @objc private func copyActions(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? Set<UUID> else { return }
        _ = copy(ids: ids)
    }

    private func copy(ids: Set<UUID>) -> Bool {
        guard !ids.isEmpty else { return false }
        return edit {
            let actions = store.tree.selectedActions(ids)
            let data = try ActionArchive(actions: actions).encoded()
            let item = NSPasteboardItem()
            item.setData(data, forType: Self.archiveType)
            item.setString(String(decoding: data, as: UTF8.self), forType: .string)
            NSPasteboard.general.clearContents()
            guard NSPasteboard.general.writeObjects([item]) else { throw ArchiveError.unavailable }
        }
    }

    @objc private func pasteActions(_ sender: NSMenuItem) {
        _ = paste(into: sender.representedObject as? UUID)
    }

    private func paste(into parent: UUID?) -> Bool {
        guard let data = pasteboardData() else { return false }
        return edit { try insert(ActionArchive.decode(data).actions, into: parent) }
    }

    private func pasteboardData() -> Data? {
        if let data = NSPasteboard.general.data(forType: Self.archiveType) { return data }
        guard let text = NSPasteboard.general.string(forType: .string), text.contains(ActionArchive.typeIdentifier) else { return nil }
        return Data(text.utf8)
    }

    @objc private func exportActions(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? Set<UUID>, let window else { return }
        let actions = store.tree.selectedActions(ids)
        guard let first = actions.first else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = actions.count == 1 ? first.title : "Zoomer Actions"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .OK, let url = panel.url else { return }
            self.edit { try ActionArchive(actions: actions).encoded().write(to: url, options: .atomic) }
        }
    }

    @objc func showImportPanel() {
        showWindow(nil)
        guard let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [Self.fileType]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            self.importActionFiles(panel.urls, into: self.insertionParent)
        }
    }

    func importActionFiles(_ urls: [URL]) {
        showWindow(nil)
        importActionFiles(urls, into: nil)
    }

    @discardableResult
    private func importActionFiles(_ urls: [URL], into parent: UUID?, at index: Int? = nil) -> Bool {
        edit {
            let actions = try urls.flatMap { url in
                guard url.pathExtension.caseInsensitiveCompare(ActionArchive.fileExtension) == .orderedSame
                else { throw ArchiveError.invalidFile }
                let handle = try FileHandle(forReadingFrom: url)
                defer { try? handle.close() }
                let data = try handle.read(upToCount: ActionArchive.maximumSize + 1) ?? Data()
                return try ActionArchive.decode(data).actions
            }
            try insert(actions, into: parent, at: index)
        }
    }

    private func insert(_ actions: [CustomAction], into parent: UUID?, at index: Int? = nil) throws {
        let ids = try store.importActions(actions, into: parent, at: index)
        reload(selecting: ids.first, reveal: parent)
        onActionsChanged?()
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

    private func droppedFiles(_ info: NSDraggingInfo) -> [URL] {
        let allowed: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: allowed) as? [URL] ?? []
        return urls.filter { $0.pathExtension.caseInsensitiveCompare(ActionArchive.fileExtension) == .orderedSame }
    }

    private func importDestination(_ item: Any?, index: Int) -> (parent: UUID?, position: Int?)? {
        let position = index == NSOutlineViewDropOnItemIndex ? nil : index
        guard let node = item as? Node else { return (nil, nil) }
        switch node.content {
        case .group: return (nil, position)
        case .page: return (nil, nil)
        case let .action(id):
            if store.tree.action(id)?.kind.acceptsChildren == true { return (id, position) }
            guard let location = store.tree.location(of: id) else { return nil }
            return (location.parent, location.index + 1)
        }
    }

    func outlineView(_ outlineView: NSOutlineView, validateDrop info: NSDraggingInfo,
                     proposedItem item: Any?, proposedChildIndex index: Int) -> NSDragOperation {
        if importDestination(item, index: index) != nil,
           (!droppedFiles(info).isEmpty || info.draggingPasteboard.data(forType: Self.archiveType) != nil) { return .copy }
        if item == nil, index >= pages.count, drop(info, on: group, index: NSOutlineViewDropOnItemIndex) != nil {
            outlineView.setDropItem(group, dropChildIndex: NSOutlineViewDropOnItemIndex)
            return .move
        }
        return drop(info, on: item, index: index) == nil ? [] : .move
    }

    func outlineView(_ outlineView: NSOutlineView, acceptDrop info: NSDraggingInfo,
                     item: Any?, childIndex index: Int) -> Bool {
        if let destination = importDestination(item, index: index) {
            let files = droppedFiles(info)
            if !files.isEmpty { return importActionFiles(files, into: destination.parent, at: destination.position) }
            if let data = info.draggingPasteboard.data(forType: Self.archiveType) {
                return edit { try insert(ActionArchive.decode(data).actions, into: destination.parent, at: destination.position) }
            }
        }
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
        let appearance = NSMenuItem(title: "Appearance…", action: #selector(openAppearance), keyEquivalent: "")
        appearance.target = self
        menu.addItem(appearance)
        let importItem = NSMenuItem(title: "Import Actions…", action: #selector(showImportPanel), keyEquivalent: "")
        importItem.target = self
        menu.addItem(importItem)
        let item = NSMenuItem(title: "Permissions…", action: #selector(openPermissions), keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.minY), in: sender)
    }

    @objc private func openAppearance() { onShowAppearance?() }

    @objc private func openPermissions() { onPermissions?() }
}
