import XCTest
@testable import Zoomer

final class InputPreferencesTests: XCTestCase {
    func testHoverUsesExactModifierSetsAndIgnoresEmptySets() {
        var settings = HoverSettings()
        XCTAssertNil(settings.operation(for: [.control, .option]))
        settings.enabled = true
        XCTAssertEqual(settings.operation(for: [.control, .option]), .move)
        XCTAssertEqual(settings.operation(for: [.control, .command]), .resize)
        XCTAssertNil(settings.operation(for: [.control, .option, .shift]))
        settings.move = []
        XCTAssertNil(settings.operation(for: []))
        settings.move = settings.resize
        XCTAssertEqual(settings.operation(for: settings.move), .resize)
    }

    func testResizingAnchorsTheOppositeCorner() {
        let frame = CGRect(x: -50, y: 75, width: 500, height: 400)
        let handle = HoverGeometry.handle(near: CGPoint(x: -40, y: 80), in: frame)
        let resized = HoverGeometry.resize(frame, by: CGPoint(x: 60, y: 75), from: handle)
        XCTAssertEqual(resized, CGRect(x: 10, y: 150, width: 440, height: 325))
        XCTAssertEqual(resized.maxX, frame.maxX)
        XCTAssertEqual(resized.maxY, frame.maxY)
    }

    func testResizingCannotInvertTheFrame() {
        let frame = CGRect(x: 0, y: 0, width: 100, height: 50)
        let handle = HoverGeometry.handle(moving: CGPoint(x: 4, y: 6), fallback: .zero)
        let result = HoverGeometry.resize(frame, by: CGPoint(x: -500, y: -500), from: handle)
        XCTAssertEqual(result, CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testControllerShortcutMatchingIsCaseInsensitiveAndRequiresAllModifiers() {
        let shortcut = ControllerShortcut(key: "k", modifiers: [.control, .option])
        XCTAssertTrue(shortcut.matches(key: "K", modifiers: [.control, .option]))
        XCTAssertFalse(shortcut.matches(key: "k", modifiers: [.option]))
        XCTAssertFalse(shortcut.matches(key: "k", modifiers: [.control, .option, .shift]))
        XCTAssertFalse(ControllerShortcut(key: "k", modifiers: []).matches(key: "k", modifiers: []))
    }

    func testInputSettingsSurviveReloadAndPreserveOtherPreferences() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let location = directory.appendingPathComponent("Actions.json")
        let store = ActionStore(fileURL: location)
        try store.editInput {
            $0.hover.enabled = true
            $0.hover.corner = .any
            $0.hover.move = [.globe, .option]
            $0.keyboard.moveStep = 40
            $0.keyboard.controller = ControllerShortcut(key: "m", modifiers: [.control, .shift])
        }
        try store.editSnap { $0.delay = 0.7 }
        let loaded = ActionStore(fileURL: location)
        XCTAssertEqual(loaded.input, store.input)
        XCTAssertEqual(loaded.snap.delay, 0.7)
        XCTAssertNil(loaded.loadError)
    }
}
