import Foundation

enum TrafficButton: String, Codable, CaseIterable {
    case zoom = "Zoom"
    case minimize = "Minimize"
    case close = "Close"
}

enum ZoomButtonClick: String, Codable, CaseIterable {
    case fullScreen = "Toggle full screen"
    case fill = "Fill screen"
    case ignore = "Do nothing"
}

enum PalettePreference: String, Codable, CaseIterable {
    case zoomer = "Zoomer palette"
    case macOS = "macOS Zoom button menu"
}

enum StandardGridSize: String, Codable, CaseIterable {
    case full = "full size"
    case compact = "compact"
}

enum PaletteCommand: String, Codable, CaseIterable {
    case fill, leftHalf, rightHalf, topHalf, bottomHalf
    case topLeft, topRight, bottomLeft, bottomRight
    case center, grow, shrink, revert, grid, actions, fullScreen

    var title: String {
        switch self {
        case .fill: return "Fill Screen"
        case .leftHalf: return "Left Half"
        case .rightHalf: return "Right Half"
        case .topHalf: return "Top Half"
        case .bottomHalf: return "Bottom Half"
        case .topLeft: return "Top Left Quarter"
        case .topRight: return "Top Right Quarter"
        case .bottomLeft: return "Bottom Left Quarter"
        case .bottomRight: return "Bottom Right Quarter"
        case .center: return "Center"
        case .grow: return "Grow"
        case .shrink: return "Shrink"
        case .revert: return "Revert"
        case .grid: return "Use Grid"
        case .actions: return "Custom Actions Menu"
        case .fullScreen: return "Toggle Full Screen"
        }
    }

    var symbol: String {
        switch self {
        case .fill: return "rectangle.fill"
        case .leftHalf: return "rectangle.lefthalf.filled"
        case .rightHalf: return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeft, .topRight, .bottomLeft, .bottomRight: return "rectangle.split.2x2"
        case .center: return "rectangle.inset.filled"
        case .grow: return "arrow.up.left.and.arrow.down.right"
        case .shrink: return "arrow.down.right.and.arrow.up.left"
        case .revert: return "arrow.uturn.backward"
        case .grid: return "square.grid.3x3"
        case .actions: return "list.bullet.rectangle"
        case .fullScreen: return "arrow.up.left.and.arrow.down.right"
        }
    }

    var region: CGRect? {
        switch self {
        case .fill: return CGRect(x: 0, y: 0, width: 1, height: 1)
        case .leftHalf: return CGRect(x: 0, y: 0, width: 0.5, height: 1)
        case .rightHalf: return CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        case .topHalf: return CGRect(x: 0, y: 0, width: 1, height: 0.5)
        case .bottomHalf: return CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        case .topLeft: return CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
        case .topRight: return CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5)
        case .bottomLeft: return CGRect(x: 0, y: 0.5, width: 0.5, height: 0.5)
        case .bottomRight: return CGRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
        default: return nil
        }
    }
}

enum PaletteSlot: Codable, Equatable {
    case command(PaletteCommand)
    case action(UUID)
}

enum PaletteSettingsError: LocalizedError {
    case full, invalidCell

    var errorDescription: String? {
        switch self {
        case .full: return "The palette can hold 61 actions. Clear a cell before adding another action."
        case .invalidCell: return "This cell is outside the palette."
        }
    }
}

struct PaletteSettings: Codable, Equatable {
    static let columns = 11
    static let rows = 6
    static let capacity = 61
    static let delayRange = 0.0...2.0
    static let sizeRange = 0.75...1.6

    var enabled = true
    var button = TrafficButton.zoom
    var delay = 0.1
    var size = 1.0
    var standardGrid = false
    var gridSize = StandardGridSize.full
    var customMenu = false
    var zoomClick = ZoomButtonClick.fullScreen
    var preference = PalettePreference.zoomer
    private(set) var slots: [Int: PaletteSlot] = [
        25: .command(.fill), 26: .command(.leftHalf), 27: .command(.rightHalf),
        28: .command(.topHalf), 29: .command(.bottomHalf), 36: .command(.grid)
    ]

    var hoverDelay: Double { min(max(delay, Self.delayRange.lowerBound), Self.delayRange.upperBound) }
    var iconScale: Double { min(max(size, Self.sizeRange.lowerBound), Self.sizeRange.upperBound) }

    func shouldShow(commandHeld: Bool) -> Bool {
        enabled && ((preference == .zoomer) != commandHeld || button != .zoom)
    }

    mutating func assign(_ slot: PaletteSlot?, at index: Int) throws {
        guard (0..<(Self.columns * Self.rows)).contains(index) else { throw PaletteSettingsError.invalidCell }
        if slot != nil, slots[index] == nil, slots.count >= Self.capacity { throw PaletteSettingsError.full }
        slots[index] = slot
    }

    mutating func removeMissingActions(where exists: (UUID) -> Bool) {
        slots = slots.filter { _, slot in
            if case let .action(id) = slot { return exists(id) }
            return true
        }
    }

    func validate() throws {
        guard slots.keys.allSatisfy({ (0..<(Self.columns * Self.rows)).contains($0) }) else {
            throw PaletteSettingsError.invalidCell
        }
        guard slots.count <= Self.capacity else { throw PaletteSettingsError.full }
    }
}
