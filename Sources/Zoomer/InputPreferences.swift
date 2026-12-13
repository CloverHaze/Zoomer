import Foundation

enum HoverModifier: String, CaseIterable, Codable {
    case globe, control, option, shift, command

    var title: String {
        switch self {
        case .globe: return "Globe fn"
        case .control: return "Control ⌃"
        case .option: return "Option ⌥"
        case .shift: return "Shift ⇧"
        case .command: return "Command ⌘"
        }
    }
}

enum HoverCornerMode: String, CaseIterable, Codable {
    case nearest, any
}

struct HoverSettings: Codable, Equatable {
    enum Operation: Equatable { case move, resize }

    var enabled = false
    var move: Set<HoverModifier> = [.control, .option]
    var resize: Set<HoverModifier> = [.control, .command]
    var corner = HoverCornerMode.nearest

    func operation(for modifiers: Set<HoverModifier>) -> Operation? {
        guard enabled, !modifiers.isEmpty else { return nil }
        if modifiers == resize { return .resize }
        if modifiers == move { return .move }
        return nil
    }
}

struct ControllerShortcut: Codable, Equatable {
    var key: String
    var modifiers: Set<ShortcutModifier>

    var label: String {
        let symbols: [ShortcutModifier: String] = [.control: "⌃", .option: "⌥", .shift: "⇧", .command: "⌘"]
        return ShortcutModifier.allCases.filter(modifiers.contains).compactMap { symbols[$0] }.joined()
            + (key == "space" ? "Space" : key.uppercased())
    }

    func matches(key: String, modifiers: Set<ShortcutModifier>) -> Bool {
        !self.modifiers.isEmpty && key.lowercased() == self.key && modifiers == self.modifiers
    }
}

struct KeyboardSettings: Codable, Equatable {
    var enabled = true
    var controller = ControllerShortcut(key: "space", modifiers: [.control, .option])
    var customActions = ControllerShortcut(key: "k", modifiers: [.control, .option])
    var moveStep = 24
    var showLegend = true
}

struct InputPreferences: Codable, Equatable {
    var hover = HoverSettings()
    var keyboard = KeyboardSettings()
}

enum HoverGeometry {
    static func handle(near point: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: point.x < frame.midX ? 0 : 1, y: point.y < frame.midY ? 0 : 1)
    }

    static func handle(moving offset: CGPoint, fallback: CGPoint) -> CGPoint {
        CGPoint(x: offset.x == 0 ? fallback.x : (offset.x < 0 ? 0 : 1),
                y: offset.y == 0 ? fallback.y : (offset.y < 0 ? 0 : 1))
    }

    static func resize(_ frame: CGRect, by offset: CGPoint, from handle: CGPoint) -> CGRect {
        let x = handle.x == 0 ? min(frame.minX + offset.x, frame.maxX - 1) : frame.minX
        let y = handle.y == 0 ? min(frame.minY + offset.y, frame.maxY - 1) : frame.minY
        let right = handle.x == 1 ? max(frame.maxX + offset.x, x + 1) : frame.maxX
        let bottom = handle.y == 1 ? max(frame.maxY + offset.y, y + 1) : frame.maxY
        return CGRect(x: x, y: y, width: right - x, height: bottom - y)
    }
}
