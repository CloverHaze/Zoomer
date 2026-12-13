import Foundation

enum GridGeometry {
    static func normalized(_ grid: GridSize) -> GridSize {
        GridSize(columns: min(max(grid.columns, 1), 64), rows: min(max(grid.rows, 1), 64))
    }

    static func selection(from first: CGPoint, to second: CGPoint, in bounds: CGRect, grid: GridSize) -> CGRect {
        guard bounds.width > 0, bounds.height > 0 else { return .zero }
        let grid = normalized(grid)
        func index(_ position: CGFloat, from minimum: CGFloat, length: CGFloat, cells: Int) -> Int {
            let fraction = min(max((position - minimum) / length, 0), 1)
            return min(Int(fraction * CGFloat(cells)), cells - 1)
        }
        let left = index(min(first.x, second.x), from: bounds.minX, length: bounds.width, cells: grid.columns)
        let right = index(max(first.x, second.x), from: bounds.minX, length: bounds.width, cells: grid.columns)
        let bottom = index(min(first.y, second.y), from: bounds.minY, length: bounds.height, cells: grid.rows)
        let top = index(max(first.y, second.y), from: bounds.minY, length: bounds.height, cells: grid.rows)
        return WindowGeometry.resolve(CGRect(x: Double(left) / Double(grid.columns),
                                            y: Double(bottom) / Double(grid.rows),
                                            width: Double(right - left + 1) / Double(grid.columns),
                                            height: Double(top - bottom + 1) / Double(grid.rows)), in: bounds)
    }
}
