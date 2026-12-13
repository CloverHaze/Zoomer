import AppKit
import SwiftUI

@MainActor
final class AppearanceWindow: NSWindowController {
    private let store: ActionStore
    private let onChange: () -> Void

    init(store: ActionStore, onChange: @escaping () -> Void) {
        self.store = store
        self.onChange = onChange
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 430, height: 195),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Zoomer Appearance"
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        window?.contentView = NSHostingView(rootView: AppearanceEditor(model: .init(store: store, onChange: onChange)))
        if #available(macOS 14, *) { NSApp.activate() } else { NSApp.activate(ignoringOtherApps: true) }
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }
}

private struct AppearanceEditor: View {
    @MainActor
    final class Model: ObservableObject {
        @Published private(set) var settings: AppearanceSettings
        @Published private(set) var error: String?
        let store: ActionStore
        let onChange: () -> Void

        init(store: ActionStore, onChange: @escaping () -> Void) {
            self.store = store
            settings = store.appearance
            self.onChange = onChange
        }

        func update<Value>(_ key: WritableKeyPath<AppearanceSettings, Value>, to value: Value) {
            do {
                try store.editAppearance { $0[keyPath: key] = value }
                settings = store.appearance
                error = nil
                onChange()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }

    @ObservedObject var model: Model

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Picker("Show Zoomer in", selection: binding(\.presentation)) {
                ForEach(AppPresentation.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            if model.settings.presentation == .background {
                Text("Open Zoomer from Applications to return to Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Toggle("Animate window moves and resizes", isOn: binding(\.animateWindows))
                .toggleStyle(.checkbox)
            if let error = model.error { Text(error).font(.caption).foregroundStyle(.red) }
        }
        .padding(22)
        .frame(width: 430, height: 195, alignment: .topLeading)
    }

    private func binding<Value>(_ key: WritableKeyPath<AppearanceSettings, Value>) -> Binding<Value> {
        Binding(get: { model.settings[keyPath: key] }, set: { model.update(key, to: $0) })
    }
}
