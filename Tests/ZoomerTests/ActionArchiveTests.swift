import XCTest
@testable import Zoomer

final class ActionArchiveTests: XCTestCase {
    func testExportAndImportRetainsLayoutAndRemapsNestedIdentities() throws {
        let presets = PresetLibrary.makeActions()
        let layout = try XCTUnwrap(presets.first { $0.title == "Layouts" })
        var folder = CustomAction(.folder, name: "Workspace")
        folder.children = [layout, ChainPreset.thirds.makeAction()]
        var shortcut = CustomAction(.center)
        shortcut.shortcut = .hotKey(key: "c", modifiers: [.option, .control])
        folder.children.append(shortcut)

        let archive = ActionArchive(actions: [folder])
        let decoded = try ActionArchive.decode(archive.encoded())
        XCTAssertEqual(decoded, archive)

        let store = ActionStore(fileURL: try location())
        let firstID = try XCTUnwrap(store.importActions(decoded.actions).first)
        let secondID = try XCTUnwrap(store.importActions(decoded.actions).first)
        let first = try XCTUnwrap(store.tree.action(firstID))
        let second = try XCTUnwrap(store.tree.action(secondID))

        XCTAssertNotEqual(first.id, folder.id)
        XCTAssertNotEqual(first.id, second.id)
        XCTAssertNotEqual(first.children[0].id, second.children[0].id)
        XCTAssertEqual(first.children[0].children[0].configuration, layout.children[0].configuration)
        XCTAssertEqual(first.children[2].shortcut, shortcut.shortcut)
        XCTAssertNil(second.children[2].shortcut)
    }

    func testMalformedAndOversizeArchivesAreRejected() throws {
        XCTAssertThrowsError(try ActionArchive.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try ActionArchive.decode(Data(count: ActionArchive.maximumSize + 1)))
        let action = CustomAction(.center)
        XCTAssertThrowsError(try ActionArchive(actions: [action, action]).encoded())
    }

    func testSelectionExportsFolderOnceAndPreservesRootOrder() throws {
        let child = CustomAction(.center)
        var folder = CustomAction(.folder)
        folder.children = [child]
        let other = CustomAction(.revert)
        var tree = ActionTree()
        try tree.add(folder)
        try tree.add(other)
        XCTAssertEqual(tree.selectedActions([other.id, child.id, folder.id]), [folder, other])
    }

    func testRecentlyDeletedPersistsAndRestoresAssignmentsAndOrder() throws {
        let path = try location()
        let first = CustomAction(.center, name: "First")
        let middle = CustomAction(.move, name: "Middle")
        let last = CustomAction(.revert, name: "Last")
        var folder = CustomAction(.folder)
        folder.children = [first, middle, last]
        let store = ActionStore(fileURL: path)
        try store.edit { try $0.add(folder) }
        try store.editPalette { try $0.assign(.action(middle.id), at: 12) }
        try store.editSnap { $0.assignments[.topLeft] = .action(middle.id) }
        try store.deleteActions([first.id, middle.id])
        XCTAssertNil(store.palette.slots[12])
        XCTAssertNil(store.snap.assignments[.topLeft])

        let reopened = ActionStore(fileURL: path)
        XCTAssertEqual(reopened.recentlyDeleted.map(\.id), [first.id, middle.id])
        try reopened.restoreDeleted(middle.id)
        try reopened.restoreDeleted(first.id)
        XCTAssertEqual(reopened.tree.action(folder.id)?.children, [first, middle, last])
        XCTAssertEqual(reopened.palette.slots[12], .action(middle.id))
        XCTAssertEqual(reopened.snap.assignments[.topLeft], .action(middle.id))
        XCTAssertTrue(ActionStore(fileURL: path).recentlyDeleted.isEmpty)
    }

    func testInstallPresetsPreservesExistingRootsAndDoesNotReseedAfterDeletion() throws {
        let path = try location()
        let existing = CustomAction(.folder, name: "Examples")
        try ActionStore(fileURL: path).edit { try $0.add(existing) }

        let updated = ActionStore(fileURL: path, installPresets: true)
        XCTAssertEqual(updated.tree.roots.first, existing)
        let tiling = try XCTUnwrap(updated.tree.roots.first { $0.title == "Tiling" })
        XCTAssertEqual(tiling.children.map(\.title), ["L: Two Up", "L: Three Up", "L: Four Up", "L: Five Up", "L: Diagonals"])
        XCTAssertTrue(updated.tree.roots.contains { $0.title == "Chains" })

        try updated.deleteActions([tiling.id])
        let reopened = ActionStore(fileURL: path, installPresets: true)
        XCTAssertFalse(reopened.tree.roots.contains { $0.title == "Tiling" })
        XCTAssertEqual(reopened.recentlyDeleted.first?.action, tiling)
    }

    private func location() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("Actions.json")
    }
}
