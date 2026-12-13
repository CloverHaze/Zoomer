import SwiftUI

struct ActionEditor: View {
    private enum ShortcutMode: String, CaseIterable {
        case none = "None", single = "Single Key", hotKey = "Hotkey"
    }

    private final class EditorState: ObservableObject {
        @Published var draft: CustomAction
        @Published var saved: CustomAction
        @Published var shortcutMode: ShortcutMode
        @Published var shortcutKey: String
        @Published var modifiers: Set<ShortcutModifier>
        @Published var error: String?
        @Published var displayTarget: UInt32?

        init(action: CustomAction) {
            draft = action
            saved = action
            shortcutKey = action.shortcut?.key ?? ""
            switch action.shortcut {
            case .none:
                shortcutMode = .none
                modifiers = []
            case .key:
                shortcutMode = .single
                modifiers = []
            case let .hotKey(_, modifiers):
                shortcutMode = .hotKey
                self.modifiers = Set(modifiers)
            }
        }
    }

    @ObservedObject private var state: EditorState
    @FocusState private var editingName: Bool

    let renameOnAppear: Bool
    let captureWindows: (() throws -> [SavedWindow])?
    let captureWindowSize: (() throws -> CGSize)?
    let onSave: (CustomAction) throws -> Void

    init(action: CustomAction, renameOnAppear: Bool, captureWindows: (() throws -> [SavedWindow])? = nil,
         captureWindowSize: (() throws -> CGSize)? = nil, onSave: @escaping (CustomAction) throws -> Void) {
        state = EditorState(action: action)
        self.renameOnAppear = renameOnAppear
        self.captureWindows = captureWindows
        self.captureWindowSize = captureWindowSize
        self.onSave = onSave
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Label(state.draft.kind.title, systemImage: state.draft.kind.symbol)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                if state.draft.kind != .menuSeparator {
                    Form {
                        TextField("Name", text: $state.draft.name)
                            .focused($editingName)
                            .onSubmit(save)
                        configurationFields
                        if state.draft.kind.canHaveShortcut { shortcutFields }
                    }
                    .formStyle(.grouped)
                    .scrollDisabled(true)
                    HStack {
                        if let error = state.error {
                            Text(error).font(.callout).foregroundStyle(.red)
                        }
                        Spacer()
                        Button("Apply", action: save)
                            .keyboardShortcut(.defaultAction)
                            .disabled(!isDirty)
                    }
                } else {
                    Divider()
                }
            }
            .padding(24)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .onAppear { if renameOnAppear { editingName = true } }
    }

    @ViewBuilder private var configurationFields: some View {
        switch state.draft.configuration {
        case let .move(dx, dy):
            integerField("Horizontal offset", value: dx, range: -20000...20000) { .move(dx: $0, dy: dy) }
            integerField("Vertical offset", value: dy, range: -20000...20000) { .move(dx: dx, dy: $0) }
        case let .resize(width, height):
            integerField("Width", value: width, range: 1...20000) { .resize(width: $0, height: height) }
            integerField("Height", value: height, range: 1...20000) { .resize(width: width, height: $0) }
            if let captureWindowSize {
                Button("Use Active Window Size") { captureSize(from: captureWindowSize) }
            }
        case let .moveAndResize(base):
            let targets = state.draft.regionTargets ?? []
            let region = targets.first(where: { $0.id == state.displayTarget })?.region ?? base
            HStack {
                Picker("Display target", selection: $state.displayTarget) {
                    Text("None").tag(Optional<UInt32>.none)
                    ForEach(targets) { Text($0.name).tag(Optional($0.id)) }
                }
                Menu {
                    ForEach(availableDisplays, id: \.id) { display in
                        Button(display.name) { addDisplayTarget(display, initial: base) }
                    }
                    if availableDisplays.isEmpty { Text("No displays available") }
                } label: {
                    Image(systemName: "plus").accessibilityLabel("Add display target")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                if let target = state.displayTarget {
                    Button { removeDisplayTarget(target) } label: {
                        Image(systemName: "minus").accessibilityLabel("Remove display target")
                    }
                    .buttonStyle(.borderless)
                }
            }
            RegionEditor(region: region, onChange: updateRegion)
            percentageField("Left", region: region, component: \.origin.x, minimum: 0, maximum: 1 - region.width)
            percentageField("Top", region: region, component: \.origin.y, minimum: 0, maximum: 1 - region.height)
            percentageField("Width", region: region, component: \.size.width, minimum: 0.01, maximum: 1 - region.minX)
            percentageField("Height", region: region, component: \.size.height, minimum: 0.01, maximum: 1 - region.minY)
        case let .moveToEdge(anchor):
            Picker("Position", selection: Binding(get: { anchor }, set: { state.draft.configuration = .moveToEdge($0) })) {
                ForEach(WindowAnchor.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        case let .moveToDisplay(direction):
            Picker("Display direction", selection: Binding(get: { direction }, set: { state.draft.configuration = .moveToDisplay($0) })) {
                ForEach(DisplayDirection.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        case let .grow(percent):
            integerField("Increase by (%)", value: percent, range: 1...200) { .grow(percent: $0) }
        case let .shrink(percent):
            integerField("Decrease by (%)", value: percent, range: 1...99) { .shrink(percent: $0) }
        case let .useGrid(landscape, portrait):
            Section("Landscape") {
                integerField("Columns", value: landscape.columns, range: 1...64) {
                    .useGrid(landscape: GridSize(columns: $0, rows: landscape.rows), portrait: portrait)
                }
                integerField("Rows", value: landscape.rows, range: 1...64) {
                    .useGrid(landscape: GridSize(columns: landscape.columns, rows: $0), portrait: portrait)
                }
            }
            Section("Portrait") {
                integerField("Columns", value: portrait.columns, range: 1...64) {
                    .useGrid(landscape: landscape, portrait: GridSize(columns: $0, rows: portrait.rows))
                }
                integerField("Rows", value: portrait.rows, range: 1...64) {
                    .useGrid(landscape: landscape, portrait: GridSize(columns: portrait.columns, rows: $0))
                }
            }
        case let .chain(mode, scope):
            Picker("Mode", selection: Binding(get: { mode }, set: { state.draft.configuration = .chain(mode: $0, scope: scope) })) {
                ForEach(ChainMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if mode == .loop {
                Picker("Track position", selection: Binding(get: { scope }, set: { state.draft.configuration = .chain(mode: mode, scope: $0) })) {
                    ForEach(ChainScope.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        case let .layout(layout):
            if let captureWindows {
                Button("Capture Current Arrangement") { capture(layout, from: captureWindows) }
            }
            if !layout.windows.isEmpty {
                SavedLayoutPreview(layout: layout)
                Text("\(layout.windows.count) saved windows").foregroundStyle(.secondary)
            }
            Picker("Apply to", selection: layoutBinding(layout, \.matching)) {
                ForEach(LayoutMatching.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Toggle("Adapt to display configuration changes", isOn: layoutBinding(layout, \.adaptToDisplays))
            Toggle("Narrow saved layout down to unobstructed windows", isOn: layoutBinding(layout, \.unobstructedOnly))
            Toggle("Include overlapping windows", isOn: layoutBinding(layout, \.includesOverlappingWindows))
        default:
            EmptyView()
        }
    }

    @ViewBuilder private var shortcutFields: some View {
        Picker("Shortcut", selection: $state.shortcutMode) {
            ForEach(ShortcutMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }
        if state.shortcutMode != .none {
            TextField("Key", text: $state.shortcutKey)
                .onChange(of: state.shortcutKey) { state.shortcutKey = String($0.prefix(1)).lowercased() }
                .onSubmit(save)
        }
        if state.shortcutMode == .hotKey {
            ForEach(ShortcutModifier.allCases, id: \.self) { modifier in
                Toggle(modifier.title, isOn: Binding(
                    get: { state.modifiers.contains(modifier) },
                    set: { if $0 { state.modifiers.insert(modifier) } else { state.modifiers.remove(modifier) } }
                ))
            }
        }
    }

    private var proposedShortcut: ActionShortcut? {
        switch state.shortcutMode {
        case .none: return nil
        case .single: return .key(state.shortcutKey)
        case .hotKey: return .hotKey(key: state.shortcutKey, modifiers: ShortcutModifier.allCases.filter(state.modifiers.contains))
        }
    }

    private var isDirty: Bool { state.saved != state.draft || proposedShortcut != state.saved.shortcut }

    private func captureSize(from source: () throws -> CGSize) {
        do {
            let size = try source()
            let width = Int(min(max(size.width, 1), 20000).rounded())
            let height = Int(min(max(size.height, 1), 20000).rounded())
            state.draft.configuration = .resize(width: width, height: height)
            state.error = nil
        } catch {
            state.error = error.localizedDescription
        }
    }

    private func capture(_ layout: SavedLayout, from source: () throws -> [SavedWindow]) {
        do {
            var copy = layout
            copy.windows = try source()
            guard !copy.windows.isEmpty else {
                state.error = "Open a window in another app before capturing a layout."
                return
            }
            state.draft.configuration = .layout(copy)
            state.error = nil
        } catch {
            state.error = error.localizedDescription
        }
    }

    private func save() {
        guard isDirty else { return }
        let name = state.draft.name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { state.error = "Enter a name for this action."; return }
        if state.shortcutMode != .none && state.shortcutKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            state.error = "Enter a shortcut key."
            return
        }
        if state.shortcutMode == .hotKey && state.modifiers.isEmpty {
            state.error = "Choose at least one modifier."
            return
        }
        var updated = state.draft
        updated.name = name
        updated.shortcut = proposedShortcut
        do {
            try onSave(updated)
            state.draft = updated
            state.saved = updated
            state.error = nil
        } catch {
            state.error = error.localizedDescription
        }
    }

    private func integerField(_ title: String, value: Int, range: ClosedRange<Int>,
                              update: @escaping (Int) -> ActionConfiguration) -> some View {
        TextField(title, value: Binding(get: { value }, set: {
            state.draft.configuration = update(min(max($0, range.lowerBound), range.upperBound))
        }), format: .number.grouping(.never))
    }

    private func percentageField(_ title: String, region: CGRect, component: WritableKeyPath<CGRect, CGFloat>,
                                 minimum: CGFloat, maximum: CGFloat) -> some View {
        TextField(title + " (%)", value: Binding(get: { Double(region[keyPath: component] * 100) }, set: {
            guard $0.isFinite else { return }
            var updated = region
            updated[keyPath: component] = min(max($0 / 100, minimum), max(minimum, maximum))
            updateRegion(updated)
        }), format: .number.precision(.fractionLength(0...2)))
    }

    private var availableDisplays: [(id: UInt32, name: String)] {
        NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            return (number.uint32Value, screen.localizedName)
        }
    }

    private func addDisplayTarget(_ display: (id: UInt32, name: String), initial region: CGRect) {
        var targets = state.draft.regionTargets ?? []
        if !targets.contains(where: { $0.id == display.id }) {
            targets.append(RegionTarget(id: display.id, name: display.name, region: region))
            state.draft.regionTargets = targets
        }
        state.displayTarget = display.id
    }

    private func removeDisplayTarget(_ id: UInt32) {
        let remaining = state.draft.regionTargets?.filter { $0.id != id } ?? []
        state.draft.regionTargets = remaining.isEmpty ? nil : remaining
        state.displayTarget = nil
    }

    private func updateRegion(_ region: CGRect) {
        if let id = state.displayTarget, var targets = state.draft.regionTargets,
           let index = targets.firstIndex(where: { $0.id == id }) {
            targets[index].region = region
            state.draft.regionTargets = targets
        } else {
            state.draft.configuration = .moveAndResize(region: region)
        }
    }

    private func layoutBinding<Value>(_ layout: SavedLayout, _ path: WritableKeyPath<SavedLayout, Value>) -> Binding<Value> {
        Binding(get: { layout[keyPath: path] }, set: {
            var updated = layout
            updated[keyPath: path] = $0
            state.draft.configuration = .layout(updated)
        })
    }
}
