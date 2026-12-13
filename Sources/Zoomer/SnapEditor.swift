import SwiftUI

struct SnapEditor: View {
    final class State: ObservableObject {
        @Published private(set) var settings: SnapSettings
        @Published private(set) var error: String?
        let tree: ActionTree
        private let store: ActionStore
        private let onChange: () -> Void

        init(store: ActionStore, onChange: @escaping () -> Void) {
            self.store = store
            settings = store.snap
            tree = store.tree
            self.onChange = onChange
        }

        func edit(_ change: (inout SnapSettings) -> Void) {
            do {
                try store.editSnap(change)
                settings = store.snap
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
            VStack(alignment: .leading, spacing: 16) {
                Toggle("Snap dragged windows to display edges and corners", isOn: value(\.enabled))
                Grid(horizontalSpacing: 7, verticalSpacing: 0) {
                    GridRow { picker(.topLeft); picker(.top); picker(.topRight) }
                        .frame(maxHeight: .infinity, alignment: .top)
                    GridRow {
                        picker(.left)
                        Color.clear.accessibilityHidden(true)
                        picker(.right)
                    }
                    .frame(maxHeight: .infinity, alignment: .center)
                    GridRow { picker(.bottomLeft); picker(.bottom); picker(.bottomRight) }
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
                .padding(9)
                .frame(height: 215)
                .background { SnapWallpaper() }
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.15)).allowsHitTesting(false) }

                HStack {
                    Text("Delay")
                    Slider(value: value(\.delay), in: SnapSettings.delayRange, step: 0.05)
                        .accessibilityLabel("Snap delay")
                        .frame(maxWidth: 165)
                    Text(state.settings.hoverDelay.formatted(.number.precision(.fractionLength(1...2))) + " second")
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("Ignore edges and corners that border on other displays", isOn: value(\.ignoreSharedEdges))
                    Toggle("Revert when dragging from a previously snapped-to position", isOn: value(\.restoreOnDrag))
                }
                Divider()
                Toggle("Snap dragged windows to drop zones via layout hot keys", isOn: value(\.layoutHotkeys))
                Text("While dragging a window, enter any layout's hot key to activate its drop zones.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let error = state.error { Text(error).foregroundStyle(.red).font(.callout) }
            }
            .toggleStyle(.checkbox)
            .padding(22)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    private func picker(_ zone: SnapZone) -> some View {
        let title: String
        let icon: String
        switch state.settings.assignments[zone] {
        case let .command(command):
            title = command.title
            icon = command.symbol
        case let .action(id):
            let action = state.tree.action(id)
            title = action?.title ?? "None"
            icon = action?.kind.symbol ?? "minus"
        case nil:
            title = "None"
            icon = "minus"
        }
        return Menu {
            Button("None") { assign(nil, to: zone) }
            Menu("Built-in Actions") {
                ForEach(PaletteCommand.allCases.filter { $0.region != nil }, id: \.self) { command in
                    Button(command.title) { assign(.command(command), to: zone) }
                }
            }
            if !state.tree.roots.isEmpty {
                Menu("Custom Actions") {
                    SnapActionChoices(actions: state.tree.roots) { assign(.action($0), to: zone) }
                }
            }
        } label: {
            Label(title, systemImage: icon).lineLimit(1)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(minWidth: 0, maxWidth: .infinity)
        .accessibilityLabel(zone.defaultCommand.title + " snap zone")
        .accessibilityValue(title)
        .help(title)
    }

    private func assign(_ assignment: SnapAssignment?, to zone: SnapZone) {
        state.edit { $0.assignments[zone] = assignment }
    }

    private func value<Value>(_ key: WritableKeyPath<SnapSettings, Value>) -> Binding<Value> {
        Binding(get: { state.settings[keyPath: key] }, set: { newValue in
            state.edit { $0[keyPath: key] = newValue }
        })
    }
}

private struct SnapActionChoices: View {
    let actions: [CustomAction]
    let choose: (UUID) -> Void

    var body: some View {
        ForEach(actions.filter { $0.kind.canHaveShortcut }) { action in
            if action.kind == .folder, !action.children.isEmpty {
                Menu(action.title) {
                    Button("Use “\(action.title)” as a menu") { choose(action.id) }
                    Divider()
                    SnapActionChoices(actions: action.children, choose: choose)
                }
            } else {
                Button(action.title) { choose(action.id) }
            }
        }
    }
}

struct SnapWallpaper: View {
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            ZStack {
                LinearGradient(colors: [Color(red: 0.31, green: 0.60, blue: 0.82),
                                        Color(red: 0.75, green: 0.82, blue: 0.96)],
                               startPoint: .topTrailing, endPoint: .bottomLeading)
                Path { path in
                    path.move(to: CGPoint(x: 0, y: size.height * 0.13))
                    path.addCurve(to: CGPoint(x: size.width, y: size.height * 0.78),
                                  control1: CGPoint(x: size.width * 0.43, y: -size.height * 0.25),
                                  control2: CGPoint(x: size.width * 0.53, y: size.height * 0.78))
                    path.addLine(to: CGPoint(x: size.width, y: size.height))
                    path.addLine(to: CGPoint(x: 0, y: size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [Color(red: 0.78, green: 0.35, blue: 0.55),
                                              Color(red: 0.99, green: 0.67, blue: 0.44)],
                                     startPoint: .bottomLeading, endPoint: .topTrailing))
                Rectangle().fill(.regularMaterial).opacity(0.6)
            }
        }
        .accessibilityHidden(true)
    }
}

struct SavedLayoutPreview: View {
    let layout: SavedLayout

    var body: some View {
        let extent = layout.windows.reduce(CGRect.null) { $0.union($1.displayFrame) }
        GeometryReader { geometry in
            if extent.width > 0, extent.height > 0 {
                let available = geometry.size
                let scale = min(available.width / extent.width, available.height / extent.height)
                let ox = (available.width - extent.width * scale) / 2
                let oy = (available.height - extent.height * scale) / 2
                ForEach(Array(layout.windows.enumerated().reversed()), id: \.offset) { index, window in
                    RoundedRectangle(cornerRadius: 5)
                        .fill(Color(nsColor: .windowBackgroundColor).opacity(layout.includes(window) ? 0.9 : 0.20))
                        .overlay {
                            Text("\(index + 1)").font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        .frame(width: max(1, window.frame.width * scale - 3),
                               height: max(1, window.frame.height * scale - 3))
                        .position(x: ox + (window.frame.midX - extent.minX) * scale,
                                  y: oy + (window.frame.midY - extent.minY) * scale)
                }
            }
        }
        .frame(height: 145)
        .background { SnapWallpaper() }
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityLabel("Saved window positions")
    }
}
