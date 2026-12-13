import SwiftUI

struct InputEditor: View {
    enum Page { case hover, keyboard }

    final class State: ObservableObject {
        @Published private(set) var preferences: InputPreferences
        @Published private(set) var error: String?
        private let store: ActionStore
        private let onChange: () -> Void

        init(store: ActionStore, onChange: @escaping () -> Void) {
            self.store = store
            preferences = store.input
            self.onChange = onChange
        }

        func edit(_ change: (inout InputPreferences) -> Void) {
            do {
                try store.editInput(change)
                preferences = store.input
                error = nil
                onChange()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    let page: Page
    @ObservedObject var state: State

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                switch page {
                case .hover:
                    hoverControls
                case .keyboard:
                    keyboardControls
                }
                if let error = state.error { Text(error).foregroundStyle(.red).font(.callout) }
            }
            .toggleStyle(.checkbox)
            .padding(22)
            .frame(maxWidth: 620)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    @ViewBuilder private var hoverControls: some View {
        Toggle("Control windows by moving the mouse while holding modifier keys", isOn: value(\.hover.enabled))
        VStack(alignment: .leading, spacing: 12) {
            card {
                HStack(alignment: .top) {
                    Text("Move hovered window as mouse moves while holding")
                    Spacer(minLength: 12)
                    hoverKeys(\.hover.move)
                }
            }
            card {
                HStack(alignment: .top) {
                    VStack(alignment: .leading) {
                        HStack(spacing: 6) {
                            Text("Resize via")
                            Picker("Resize corner", selection: value(\.hover.corner)) {
                                ForEach(HoverCornerMode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .labelsHidden()
                            .fixedSize()
                            Text("corner")
                        }
                        Text("while holding")
                    }
                    Spacer(minLength: 12)
                    hoverKeys(\.hover.resize)
                }
            }
        }
        .disabled(!state.preferences.hover.enabled)
        if state.preferences.hover.move == state.preferences.hover.resize, !state.preferences.hover.move.isEmpty {
            Text("Resize takes priority when the modifier sets match.").font(.caption).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var keyboardControls: some View {
        Toggle("Enable keyboard controller", isOn: value(\.keyboard.enabled))
        VStack(alignment: .leading, spacing: 12) {
            shortcut("Show window controls", at: \.keyboard.controller)
            shortcut("Show custom actions", at: \.keyboard.customActions)
            Toggle("Show keyboard legend", isOn: value(\.keyboard.showLegend))
            Stepper(value: value(\.keyboard.moveStep), in: 4...200, step: 4) {
                Text("Move by \(state.preferences.keyboard.moveStep) points")
            }
        }
        .disabled(!state.preferences.keyboard.enabled)
        if state.preferences.keyboard.controller == state.preferences.keyboard.customActions {
            Text("Choose different shortcuts to open each controller.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func hoverKeys(_ key: WritableKeyPath<InputPreferences, Set<HoverModifier>>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(HoverModifier.allCases, id: \.self) { modifier in
                Toggle(modifier.title, isOn: member(modifier, at: key))
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func shortcut(_ title: String, at path: WritableKeyPath<InputPreferences, ControllerShortcut>) -> some View {
        card {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(title)
                    Spacer()
                    Picker(title, selection: value(path.appending(path: \.key))) {
                        Text("Space").tag("space")
                        ForEach(Array("abcdefghijklmnopqrstuvwxyz0123456789").map(String.init), id: \.self) {
                            Text($0.uppercased()).tag($0)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                HStack(spacing: 12) {
                    ForEach(ShortcutModifier.allCases, id: \.self) { modifier in
                        Toggle(modifier.title, isOn: member(modifier, at: path.appending(path: \.modifiers)))
                    }
                }
                if state.preferences[keyPath: path].modifiers.isEmpty {
                    Text("Choose at least one modifier.").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func value<Value>(_ key: WritableKeyPath<InputPreferences, Value>) -> Binding<Value> {
        Binding(get: { state.preferences[keyPath: key] }, set: { newValue in
            state.edit { $0[keyPath: key] = newValue }
        })
    }

    private func member<Value: Hashable>(_ item: Value, at key: WritableKeyPath<InputPreferences, Set<Value>>) -> Binding<Bool> {
        Binding(get: { state.preferences[keyPath: key].contains(item) }, set: { included in
            state.edit { preferences in
                if included { preferences[keyPath: key].insert(item) } else { preferences[keyPath: key].remove(item) }
            }
        })
    }
}
