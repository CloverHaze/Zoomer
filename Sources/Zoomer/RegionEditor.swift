import SwiftUI

struct RegionEditor: View {
    let region: CGRect
    let onChange: (CGRect) -> Void

    private final class Selection: ObservableObject {
        @Published var rect: CGRect?
    }

    @ObservedObject private var selection = Selection()
    private let grid = GridSize(columns: 18, rows: 12)

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let bounds = CGRect(origin: .zero, size: size)
            let active = selection.rect ?? region
            ZStack(alignment: .topLeading) {
                SnapWallpaper()
                RoundedRectangle(cornerRadius: 3)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.86))
                    .frame(width: active.width * size.width, height: active.height * size.height)
                    .offset(x: active.minX * size.width, y: active.minY * size.height)
                Path { path in
                    for column in 1..<grid.columns {
                        let x = size.width * CGFloat(column) / CGFloat(grid.columns)
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    for row in 1..<grid.rows {
                        let y = size.height * CGFloat(row) / CGFloat(grid.rows)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                .stroke(Color.primary.opacity(0.16), lineWidth: 0.75)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { selection.rect = normalized($0, in: bounds) }
                .onEnded {
                    onChange(normalized($0, in: bounds))
                    selection.rect = nil
                })
        }
        .frame(height: 200)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(.primary.opacity(0.19)).allowsHitTesting(false) }
        .accessibilityLabel("Window placement grid. You can also edit the region using the percentage fields.")
    }

    private func normalized(_ gesture: DragGesture.Value, in bounds: CGRect) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return region }
        let cells = GridGeometry.selection(from: gesture.startLocation, to: gesture.location, in: bounds, grid: grid)
        return CGRect(x: cells.minX / bounds.width, y: cells.minY / bounds.height,
                      width: cells.width / bounds.width, height: cells.height / bounds.height)
    }
}
