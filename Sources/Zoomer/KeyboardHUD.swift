import AppKit
import SwiftUI

@MainActor
final class KeyboardHUD: NSPanel {
    struct Row: Identifiable {
        let id: UUID
        let title: String
        let symbol: String
        let folder: Bool
        let shortcut: String?
        let selected: Bool
        let kind: ActionKind
    }

    struct LegendRow: Identifiable {
        var id: String { key }
        let key: String
        let title: String
        let symbol: String
    }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        setAccessibilityLabel("Zoomer Keyboard Controller")
    }

    func showControls(on screen: NSScreen, legend: [LegendRow]) {
        let height: CGFloat = legend.isEmpty ? 222 : 259 + CGFloat(legend.count) * 19
        show(size: CGSize(width: 356, height: height), on: screen) {
            VStack(spacing: 17) {
                VStack(spacing: 5) {
                    direction("arrow.up")
                    HStack(spacing: 13) {
                        direction("arrow.left")
                        ZStack {
                            RoundedRectangle(cornerRadius: 22).fill(.regularMaterial)
                            Image(systemName: "rectangle.split.2x1")
                                .font(.system(size: 47, weight: .semibold))
                                .foregroundStyle(Color(red: 0.49, green: 0.28, blue: 0.58))
                        }
                        .frame(width: 105, height: 105)
                        direction("arrow.right")
                    }
                    direction("arrow.down")
                }
                if !legend.isEmpty {
                    Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 5) {
                        ForEach(legend) { row in
                            GridRow {
                                Text(row.key).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                Image(systemName: row.symbol).frame(width: 19)
                                Text(row.title).lineLimit(1)
                            }
                        }
                    }
                    .font(.system(size: 12))
                    .padding(13)
                    .frame(maxWidth: .infinity)
                    .background {
                        RoundedRectangle(cornerRadius: 11)
                            .fill(Color(red: 1, green: 0.85, blue: 0.72).opacity(0.94))
                    }
                    .environment(\.colorScheme, .light)
                }
            }
            .padding(10)
        }
    }

    func showActions(title: String, rows: [Row], on screen: NSScreen) {
        let height = CGFloat(rows.count) * 31 + 76
        show(size: CGSize(width: 310, height: max(110, height)), on: screen) {
            VStack(spacing: 7) {
                Text(title).font(.headline).foregroundStyle(.secondary).padding(.vertical, 5)
                if rows.isEmpty { Text("No custom actions").foregroundStyle(.secondary) }
                ForEach(rows) { row in
                    HStack(spacing: 10) {
                        if row.kind == .menuSeparator {
                            Divider()
                        } else {
                            Image(systemName: row.symbol).frame(width: 20)
                            Text(row.title).lineLimit(1)
                            Spacer()
                            if let shortcut = row.shortcut { Text(shortcut).foregroundStyle(.secondary) }
                            if row.folder { Image(systemName: "chevron.right").font(.caption.weight(.semibold)) }
                        }
                    }
                    .frame(height: 25)
                    .padding(.horizontal, 10)
                    .foregroundStyle(row.selected ? Color.white : .primary)
                    .background {
                        if row.selected { RoundedRectangle(cornerRadius: 6).fill(Color.accentColor) }
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 13))
        }
    }

    private func show<Content: View>(size: CGSize, on screen: NSScreen, @ViewBuilder content: () -> Content) {
        let bounds = screen.visibleFrame
        let actual = CGSize(width: size.width, height: min(size.height, bounds.height))
        contentView = NSHostingView(rootView: content().frame(width: actual.width, height: actual.height))
        setFrame(CGRect(x: bounds.midX - actual.width / 2, y: bounds.midY - actual.height / 2,
                        width: actual.width, height: actual.height), display: true)
        orderFrontRegardless()
    }

    private func direction(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.system(size: 31, weight: .black))
            .foregroundStyle(Color(red: 1, green: 0.91, blue: 0.92))
            .shadow(color: .black.opacity(0.32), radius: 3, y: 1)
            .frame(width: 47, height: 38)
    }
}
