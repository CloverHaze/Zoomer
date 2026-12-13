import XCTest
@testable import Zoomer

final class PaletteSettingsTests: XCTestCase {
    func testAssignmentsRespectCapacityAndAllowReplacement() throws {
        var palette = PaletteSettings()
        for index in 0..<(PaletteSettings.columns * PaletteSettings.rows) {
            try palette.assign(nil, at: index)
        }
        for index in 0..<PaletteSettings.capacity {
            try palette.assign(.command(.center), at: index)
        }
        XCTAssertThrowsError(try palette.assign(.command(.center), at: 61))
        XCTAssertThrowsError(try palette.assign(.command(.center), at: 66))
        try palette.assign(.command(.revert), at: 60)
        try palette.assign(nil, at: 0)
        try palette.assign(.command(.leftHalf), at: 65)
        XCTAssertEqual(palette.slots.count, 61)
        XCTAssertEqual(palette.slots[65], .command(.leftHalf))
    }

    func testCommandSwitchesMenusForZoomButton() {
        var palette = PaletteSettings()
        XCTAssertTrue(palette.shouldShow(commandHeld: false))
        XCTAssertFalse(palette.shouldShow(commandHeld: true))
        palette.preference = .macOS
        XCTAssertFalse(palette.shouldShow(commandHeld: false))
        XCTAssertTrue(palette.shouldShow(commandHeld: true))
        palette.button = .minimize
        XCTAssertTrue(palette.shouldShow(commandHeld: false))
        XCTAssertTrue(palette.shouldShow(commandHeld: true))
        palette.enabled = false
        XCTAssertFalse(palette.shouldShow(commandHeld: true))
    }

    func testLegacyLibraryKeepsActionsAndReceivesPaletteDefaults() throws {
        let url = try temporaryFile()
        var tree = ActionTree()
        try tree.add(CustomAction(.center))
        struct PriorDocument: Encodable {
            let version = 1
            let tree: ActionTree
        }
        try JSONEncoder().encode(PriorDocument(tree: tree)).write(to: url)
        let store = ActionStore(fileURL: url)
        XCTAssertNil(store.loadError)
        XCTAssertEqual(store.tree, tree)
        XCTAssertEqual(store.palette, PaletteSettings())
    }

    func testPalettePersistsAndDeletedActionsClearTheirSlots() throws {
        let url = try temporaryFile()
        let store = ActionStore(fileURL: url)
        let folder = CustomAction(.folder)
        try store.edit { try $0.add(folder) }
        try store.editPalette {
            $0.delay = 0.35
            $0.button = .close
            $0.zoomClick = .ignore
            $0.customMenu = true
            try $0.assign(.action(folder.id), at: 65)
        }
        let reopened = ActionStore(fileURL: url)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.palette, store.palette)
        XCTAssertEqual(reopened.palette.slots[65], .action(folder.id))
        try reopened.edit { try $0.remove(folder.id) }
        let afterDelete = ActionStore(fileURL: url)
        XCTAssertNil(afterDelete.palette.slots[65])
        XCTAssertEqual(afterDelete.palette.delay, 0.35)
    }

    func testPaletteFitsNearDisplayEdges() {
        let display = CGRect(x: -900, y: -760, width: 900, height: 740)
        let topLeftButton = CGRect(x: -896, y: -740, width: 15, height: 15)
        let bottomRightButton = CGRect(x: -23, y: -50, width: 15, height: 15)
        let size = CGSize(width: 230, height: 142)
        let below = WindowGeometry.paletteFrame(size: size, near: topLeftButton, in: display)
        let above = WindowGeometry.paletteFrame(size: size, near: bottomRightButton, in: display)
        XCTAssertEqual(below.minX, display.minX)
        XCTAssertEqual(below.minY, topLeftButton.maxY + 1)
        XCTAssertEqual(above.maxX, display.maxX)
        XCTAssertEqual(above.maxY, bottomRightButton.minY - 1)
    }

    private func temporaryFile() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("Actions.json")
    }
}
