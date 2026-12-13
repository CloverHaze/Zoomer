import AppKit
import SwiftUI

extension PaletteCommand {
    var image: NSImage {
        guard let region else {
            return NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage()
        }
        let image = NSImage(size: NSSize(width: 21, height: 16), flipped: true) { _ in
            let outline = NSRect(x: 1, y: 1.5, width: 19, height: 13)
            NSColor.black.set()
            let border = NSBezierPath(roundedRect: outline, xRadius: 3, yRadius: 3)
            border.lineWidth = 1.3
            border.stroke()
            let inner = outline.insetBy(dx: 2.5, dy: 2.5)
            let fill = WindowGeometry.resolve(region, in: inner)
            NSBezierPath(roundedRect: fill, xRadius: 1, yRadius: 1).fill()
            return true
        }
        image.isTemplate = true
        return image
    }
}

struct PaletteEditor: View {
    final class State: ObservableObject {
        @Published private(set) var preferences: PaletteSettings
        @Published private(set) var error: String?
        let tree: ActionTree
        private let store: ActionStore
        private let onChange: () -> Void

        init(store: ActionStore, onChange: @escaping () -> Void) {
            self.store = store
            preferences = store.palette
            tree = store.tree
            self.onChange = onChange
        }

        func edit(_ change: (inout PaletteSettings) throws -> Void) {
            do {
                try store.editPalette(change)
                preferences = store.palette
                error = nil
                onChange()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    @ObservedObject var state: State

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 5) {
                    Toggle("Pop up palette when hovering over a", isOn: value(\.enabled))
                    Picker("Traffic-light button", selection: value(\.button)) {
                        ForEach(TrafficButton.allCases, id: \.self) { button in
                            Label(button.rawValue, systemImage: "circle.fill")
                                .foregroundStyle(buttonColor(button))
                                .tag(button)
                        }
                    }
                    .labelsHidden()
                    Text("button")
                    Spacer(minLength: 0)
                }

                if state.preferences.button == .zoom {
                    Text("Hovering over the green button opens the placement grid.")
                        .foregroundStyle(.secondary)
                } else {
                    actionSlots
                }

                HStack(spacing: 16) {
                    HStack(spacing: 7) {
                        Text("Delay")
                        Slider(value: value(\.delay), in: PaletteSettings.delayRange, step: 0.05)
                            .accessibilityLabel("Delay")
                        Text(state.preferences.hoverDelay.formatted(.number.precision(.fractionLength(1...2))) + " second")
                            .monospacedDigit()
                    }
                    HStack(spacing: 7) {
                        Text("Size")
                        Slider(value: value(\.size), in: PaletteSettings.sizeRange, step: 0.05)
                            .accessibilityLabel("Size")
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 9) {
                    HStack(spacing: 5) {
                        if state.preferences.button != .zoom {
                            Toggle("Enable", isOn: value(\.standardGrid))
                                .accessibilityLabel("Enable standard grid")
                        }
                        Picker("Grid size", selection: value(\.gridSize)) {
                            ForEach(StandardGridSize.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        .disabled(state.preferences.button != .zoom && !state.preferences.standardGrid)
                        Text("standard grid")
                    }
                    if state.preferences.button != .zoom {
                        Toggle("Enable custom actions menu", isOn: value(\.customMenu))
                    }
                    HStack(spacing: 7) {
                        Picker("Zoom button click", selection: value(\.zoomClick)) {
                            ForEach(ZoomButtonClick.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        Text("when clicking a Zoom button")
                    }
                }
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 7) {
                        Text("Show")
                        Picker("Default menu", selection: value(\.preference)) {
                            ForEach(PalettePreference.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                        }
                        .labelsHidden()
                        Text("by default")
                    }
                    Text(menuHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let error = state.error { Text(error).foregroundStyle(.red).font(.callout) }
            }
            .toggleStyle(.checkbox)
            .padding(22)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private var actionSlots: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: PaletteSettings.columns),
                  spacing: 4) {
            ForEach(0..<(PaletteSettings.columns * PaletteSettings.rows), id: \.self) { index in
                slot(index)
            }
        }
    }

    private func slot(_ index: Int) -> some View {
        let content = state.preferences.slots[index]
        let row = index / PaletteSettings.columns + 1
        let column = index % PaletteSettings.columns + 1
        let image: NSImage?
        let accent: Bool
        switch content {
        case let .command(command):
            image = command.image
            accent = false
        case let .action(id):
            image = state.tree.action(id).flatMap { NSImage(systemSymbolName: $0.kind.symbol, accessibilityDescription: nil) }
            accent = true
        case nil:
            image = nil
            accent = false
        }
        return PaletteSlotButton(
            image: image, title: "Row \(row), column \(column)", value: slotTitle(content),
            accent: accent, actions: state.tree.roots, select: { set($0, at: index) }
        )
        .frame(minWidth: 0, maxWidth: .infinity)
        .frame(height: 33)
        .background {
            RoundedRectangle(cornerRadius: 5)
                .fill(Color.primary.opacity(content == nil ? 0.035 : 0.11))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(Color.primary.opacity(0.18))
                .allowsHitTesting(false)
        }
    }

    private func slotTitle(_ slot: PaletteSlot?) -> String {
        switch slot {
        case let .command(command): return command.title
        case let .action(id): return state.tree.action(id)?.title ?? "Empty"
        case nil: return "Empty"
        }
    }

    private func value<Value>(_ key: WritableKeyPath<PaletteSettings, Value>) -> Binding<Value> {
        Binding(get: { state.preferences[keyPath: key] }, set: { value in
            state.edit { $0[keyPath: key] = value }
        })
    }

    private func set(_ slot: PaletteSlot?, at index: Int) {
        state.edit { try $0.assign(slot, at: index) }
    }

    private var menuHint: String {
        if state.preferences.button != .zoom {
            return "The macOS Zoom menu is available on the green button."
        }
        return state.preferences.preference == .zoomer
            ? "Press Command ⌘ while hovering to switch to macOS Zoom button menu."
            : "Press Command ⌘ while hovering over the Zoom button to show the Zoomer palette."
    }

    private func buttonColor(_ button: TrafficButton) -> Color {
        switch button {
        case .zoom: return .green
        case .minimize: return .yellow
        case .close: return .red
        }
    }
}

private struct PaletteSlotButton: NSViewRepresentable {
    let image: NSImage?
    let title: String
    let value: String
    let accent: Bool
    let actions: [CustomAction]
    let select: (PaletteSlot?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: "", target: context.coordinator, action: #selector(Coordinator.open(_:)))
        button.isBordered = false
        button.imagePosition = .imageOnly
        button.imageScaling = .scaleProportionallyDown
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        button.image = image
        button.contentTintColor = accent ? .controlAccentColor : .labelColor
        button.toolTip = value
        button.setAccessibilityLabel(title)
        button.setAccessibilityValue(value)
        context.coordinator.actions = actions
        context.coordinator.select = select
    }

    @MainActor
    final class Coordinator: NSObject {
        var actions: [CustomAction] = []
        var select: ((PaletteSlot?) -> Void)?

        private struct Choice { let value: PaletteSlot? }

        @objc func open(_ button: NSButton) {
            let menu = NSMenu()
            menu.addItem(item("None", .init(value: nil)))
            let commands = NSMenu()
            for command in PaletteCommand.allCases {
                commands.addItem(item(command.title, .init(value: .command(command)), image: command.image))
            }
            appendSubmenu("Built-in Actions", commands, to: menu)
            let custom = actionMenu(actions)
            if !custom.items.isEmpty { appendSubmenu("Custom Actions", custom, to: menu) }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY), in: button)
        }

        private func actionMenu(_ actions: [CustomAction]) -> NSMenu {
            let menu = NSMenu()
            for action in actions where action.kind.canHaveShortcut {
                let image = NSImage(systemSymbolName: action.kind.symbol, accessibilityDescription: nil)
                if action.kind == .folder, !action.children.isEmpty {
                    let children = actionMenu(action.children)
                    children.insertItem(.separator(), at: 0)
                    children.insertItem(item("Use “\(action.title)” as a submenu", .init(value: .action(action.id))), at: 0)
                    appendSubmenu(action.title, children, to: menu, image: image)
                } else {
                    menu.addItem(item(action.title, .init(value: .action(action.id)), image: image))
                }
            }
            return menu
        }

        private func appendSubmenu(_ title: String, _ submenu: NSMenu, to menu: NSMenu, image: NSImage? = nil) {
            let branch = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            branch.image = image
            branch.submenu = submenu
            menu.addItem(branch)
        }

        private func item(_ title: String, _ choice: Choice, image: NSImage? = nil) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
            item.image = image
            item.target = self
            item.representedObject = choice
            return item
        }

        @objc private func choose(_ item: NSMenuItem) {
            guard let choice = item.representedObject as? Choice else { return }
            select?(choice.value)
        }
    }
}
