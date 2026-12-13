import Foundation

enum ActionKind: String, Codable, CaseIterable {
    case move, resize, moveAndResize, moveToEdge, moveToDisplay, center, grow, shrink
    case toggleFullScreen, useGrid, revert, layout, folder, chain, menuHeader, menuSeparator

    var title: String {
        switch self {
        case .move: return "Move"
        case .resize: return "Resize"
        case .moveAndResize: return "Move & Resize"
        case .moveToEdge: return "Move to Edge or Corner"
        case .moveToDisplay: return "Move to Other Display"
        case .center: return "Center"
        case .grow: return "Grow"
        case .shrink: return "Shrink"
        case .toggleFullScreen: return "Toggle Full Screen"
        case .useGrid: return "Use Grid"
        case .revert: return "Revert"
        case .layout: return "Layout"
        case .folder: return "Folder"
        case .chain: return "Chain"
        case .menuHeader: return "Menu Header"
        case .menuSeparator: return "Menu Separator"
        }
    }

    var symbol: String {
        switch self {
        case .move: return "arrow.left.and.right"
        case .resize: return "arrow.up.left.and.arrow.down.right"
        case .moveAndResize: return "rectangle.inset.filled"
        case .moveToEdge: return "rectangle.lefthalf.filled"
        case .moveToDisplay: return "rectangle.on.rectangle"
        case .center: return "dot.scope"
        case .grow: return "arrow.up.left.and.arrow.down.right"
        case .shrink: return "arrow.down.right.and.arrow.up.left"
        case .toggleFullScreen: return "arrow.up.left.and.arrow.down.right"
        case .useGrid: return "square.grid.3x3"
        case .revert: return "arrow.uturn.backward"
        case .layout: return "rectangle.split.2x1"
        case .folder: return "folder"
        case .chain: return "link"
        case .menuHeader: return "textformat"
        case .menuSeparator: return "minus"
        }
    }

    var acceptsChildren: Bool { self == .folder || self == .chain }
    var canHaveShortcut: Bool { self != .menuHeader && self != .menuSeparator }
}

struct GridSize: Codable, Equatable {
    var columns = 12
    var rows = 8
}

enum WindowAnchor: String, Codable, CaseIterable {
    case topLeft, top, topRight, left, center, right, bottomLeft, bottom, bottomRight

    var title: String {
        switch self {
        case .topLeft: return "Top Left"
        case .top: return "Top"
        case .topRight: return "Top Right"
        case .left: return "Left"
        case .center: return "Center"
        case .right: return "Right"
        case .bottomLeft: return "Bottom Left"
        case .bottom: return "Bottom"
        case .bottomRight: return "Bottom Right"
        }
    }

    var alignment: CGPoint {
        switch self {
        case .topLeft: return .zero
        case .top: return CGPoint(x: 0.5, y: 0)
        case .topRight: return CGPoint(x: 1, y: 0)
        case .left: return CGPoint(x: 0, y: 0.5)
        case .center: return CGPoint(x: 0.5, y: 0.5)
        case .right: return CGPoint(x: 1, y: 0.5)
        case .bottomLeft: return CGPoint(x: 0, y: 1)
        case .bottom: return CGPoint(x: 0.5, y: 1)
        case .bottomRight: return CGPoint(x: 1, y: 1)
        }
    }
}

enum DisplayDirection: String, Codable, CaseIterable {
    case left, right, above, below

    var title: String { rawValue.capitalized }
}

enum ChainMode: String, Codable, CaseIterable {
    case combined, loop

    var title: String { self == .combined ? "Run all as one combined action" : "Loop" }
}

enum ChainScope: String, Codable, CaseIterable {
    case perWindow, global

    var title: String { self == .perWindow ? "Per window" : "Globally" }
}

enum LayoutMatching: String, Codable, CaseIterable {
    case appSpecific, anyWindowActiveFirst

    var title: String { self == .appSpecific ? "Specific apps" : "Any windows — active window first" }
}

struct SavedWindow: Codable, Equatable {
    var frame: CGRect
    var displayFrame: CGRect
    var displayID: UInt32
    var bundleIdentifier: String?
    var title: String?
    var appWindowIndex: Int?
    var isObstructed: Bool
}

struct SavedLayout: Codable, Equatable {
    var matching: LayoutMatching = .appSpecific
    var adaptToDisplays = true
    var unobstructedOnly = false
    var includesOverlappingWindows = true
    var windows: [SavedWindow] = []
}

enum ShortcutModifier: String, Codable, CaseIterable {
    case control, option, shift, command

    var title: String { rawValue.capitalized }
}

enum ActionShortcut: Codable, Equatable {
    case key(String)
    case hotKey(key: String, modifiers: [ShortcutModifier])

    var key: String {
        switch self {
        case let .key(key), let .hotKey(key, _): return key
        }
    }
}

enum ActionConfiguration: Codable, Equatable {
    case move(dx: Int, dy: Int)
    case resize(width: Int, height: Int)
    case moveAndResize(region: CGRect)
    case moveToEdge(WindowAnchor)
    case moveToDisplay(DisplayDirection)
    case center
    case grow(percent: Int)
    case shrink(percent: Int)
    case toggleFullScreen
    case useGrid(landscape: GridSize, portrait: GridSize)
    case revert
    case layout(SavedLayout)
    case folder
    case chain(mode: ChainMode, scope: ChainScope)
    case menuHeader
    case menuSeparator

    var kind: ActionKind {
        switch self {
        case .move: return .move
        case .resize: return .resize
        case .moveAndResize: return .moveAndResize
        case .moveToEdge: return .moveToEdge
        case .moveToDisplay: return .moveToDisplay
        case .center: return .center
        case .grow: return .grow
        case .shrink: return .shrink
        case .toggleFullScreen: return .toggleFullScreen
        case .useGrid: return .useGrid
        case .revert: return .revert
        case .layout: return .layout
        case .folder: return .folder
        case .chain: return .chain
        case .menuHeader: return .menuHeader
        case .menuSeparator: return .menuSeparator
        }
    }

    static func defaults(for kind: ActionKind) -> Self {
        switch kind {
        case .move: return .move(dx: 40, dy: 0)
        case .resize: return .resize(width: 800, height: 600)
        case .moveAndResize: return .moveAndResize(region: CGRect(x: 0, y: 0, width: 0.5, height: 1))
        case .moveToEdge: return .moveToEdge(.left)
        case .moveToDisplay: return .moveToDisplay(.right)
        case .center: return .center
        case .grow: return .grow(percent: 10)
        case .shrink: return .shrink(percent: 10)
        case .toggleFullScreen: return .toggleFullScreen
        case .useGrid: return .useGrid(landscape: GridSize(), portrait: GridSize(columns: 8, rows: 12))
        case .revert: return .revert
        case .layout: return .layout(SavedLayout())
        case .folder: return .folder
        case .chain: return .chain(mode: .combined, scope: .perWindow)
        case .menuHeader: return .menuHeader
        case .menuSeparator: return .menuSeparator
        }
    }
}

struct RegionTarget: Codable, Equatable, Identifiable {
    let id: UInt32
    let name: String
    var region: CGRect
}

struct CustomAction: Identifiable, Codable, Equatable {
    var id = UUID()
    var name: String
    var configuration: ActionConfiguration
    var shortcut: ActionShortcut?
    var regionTargets: [RegionTarget]?
    var children: [CustomAction] = []

    var kind: ActionKind { configuration.kind }
    var title: String { kind == .menuSeparator ? kind.title : name }

    init(_ kind: ActionKind, name: String? = nil) {
        self.name = name ?? kind.title
        configuration = .defaults(for: kind)
    }

    func duplicated() -> CustomAction {
        var copy = self
        copy.id = UUID()
        copy.shortcut = nil
        copy.children = children.map { $0.duplicated() }
        return copy
    }
}
