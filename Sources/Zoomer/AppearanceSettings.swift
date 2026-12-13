import Foundation

enum AppPresentation: String, CaseIterable, Codable {
    case menuBar = "Menu bar"
    case dock = "Dock"
    case both = "Menu bar and Dock"
    case background = "Background"

    var showsDock: Bool { self == .dock || self == .both }
    var showsMenuBar: Bool { self == .menuBar || self == .both }
}

struct AppearanceSettings: Codable, Equatable {
    var presentation = AppPresentation.menuBar
    var animateWindows = true
}
