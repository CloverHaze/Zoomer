import Foundation

enum SnapZone: String, Codable, CaseIterable {
    case topLeft, top, topRight, left, right, bottomLeft, bottom, bottomRight

    var defaultCommand: PaletteCommand {
        switch self {
        case .topLeft: return .topLeft
        case .top: return .topHalf
        case .topRight: return .topRight
        case .left: return .leftHalf
        case .right: return .rightHalf
        case .bottomLeft: return .bottomLeft
        case .bottom: return .bottomHalf
        case .bottomRight: return .bottomRight
        }
    }
}

enum SnapAssignment: Codable, Equatable {
    case command(PaletteCommand)
    case action(UUID)
}

struct SnapSettings: Codable, Equatable {
    static let delayRange = 0.0...2.0

    var enabled = true
    var delay = 0.2
    var ignoreSharedEdges = false
    var restoreOnDrag = true
    var layoutHotkeys = true
    var assignments: [SnapZone: SnapAssignment] = Dictionary(
        uniqueKeysWithValues: SnapZone.allCases.map { ($0, .command($0.defaultCommand)) }
    )

    var hoverDelay: TimeInterval { min(max(delay, Self.delayRange.lowerBound), Self.delayRange.upperBound) }

    mutating func removeMissingActions(where exists: (UUID) -> Bool) {
        assignments = assignments.filter { _, assignment in
            if case let .action(id) = assignment { return exists(id) }
            return true
        }
    }
}
