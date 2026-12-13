import XCTest
@testable import Zoomer

final class ActionStoreTests: XCTestCase {
    func testEveryConfigurationRoundTrips() throws {
        let actions = ActionKind.allCases.map { CustomAction($0) }
        let payload = try JSONEncoder().encode(actions)
        XCTAssertEqual(try JSONDecoder().decode([CustomAction].self, from: payload), actions)
    }

    func testStoreReloadsNestedActionsWithShortcutsAndLayout() throws {
        let url = try temporaryFile()
        let store = ActionStore(fileURL: url)
        XCTAssertNil(store.loadError)
        var chain = CustomAction(.chain, name: "Thirds")
        chain.configuration = .chain(mode: .loop, scope: .global)
        chain.shortcut = .hotKey(key: "t", modifiers: [.control, .option])
        chain.children = [CustomAction(.moveAndResize, name: "Left third")]

        var saved = CustomAction(.layout)
        let frame = CGRect(x: -50, y: 25, width: 300, height: 200)
        saved.configuration = .layout(SavedLayout(
            matching: .anyWindowActiveFirst, includesOverlappingWindows: false,
            windows: [SavedWindow(frame: frame, displayFrame: frame, displayID: 42,
                                  bundleIdentifier: "com.apple.finder", title: "Documents",
                                  appWindowIndex: 0, isObstructed: false)]
        ))
        try store.edit {
            try $0.add(chain)
            try $0.add(saved)
        }
        let reopened = ActionStore(fileURL: url)
        XCTAssertNil(reopened.loadError)
        XCTAssertEqual(reopened.tree, store.tree)
    }

    func testReorderingAndCyclePrevention() throws {
        let first = CustomAction(.center)
        let second = CustomAction(.revert)
        let outer = CustomAction(.folder)
        let inner = CustomAction(.folder)
        var tree = ActionTree()
        try tree.add(first)
        try tree.add(second)
        try tree.move(first.id, to: nil, at: 2)
        XCTAssertEqual(tree.roots.map(\.id), [second.id, first.id])
        try tree.add(outer)
        try tree.add(inner, to: outer.id)
        try tree.move(first.id, to: inner.id, at: nil)
        XCTAssertEqual(tree.action(inner.id)?.children.map(\.id), [first.id])
        let intact = tree
        XCTAssertThrowsError(try tree.move(outer.id, to: inner.id, at: nil))
        XCTAssertEqual(tree, intact)
        try tree.move(first.id, to: nil, at: 0)
        XCTAssertEqual(tree.roots.first?.id, first.id)
    }

    func testDuplicateMakesFreshIdentitiesForDescendants() {
        var child = CustomAction(.center)
        child.shortcut = .key("c")
        var folder = CustomAction(.folder)
        folder.children = [child]
        let copy = folder.duplicated()
        XCTAssertNotEqual(copy.id, folder.id)
        XCTAssertNotEqual(copy.children.first?.id, child.id)
        XCTAssertNil(copy.children.first?.shortcut)
        XCTAssertEqual(copy.children.first?.configuration, child.configuration)
    }

    func testUnreadableLibraryIsPreserved() throws {
        let url = try temporaryFile()
        let damaged = Data("broken JSON".utf8)
        try damaged.write(to: url)
        let store = ActionStore(fileURL: url)
        XCTAssertNotNil(store.loadError)
        XCTAssertThrowsError(try store.edit { try $0.add(CustomAction(.move)) })
        XCTAssertEqual(try Data(contentsOf: url), damaged)
    }

    func testFailedWriteDoesNotChangeInMemoryTree() throws {
        let url = try temporaryFile()
        let store = ActionStore(fileURL: url)
        try FileManager.default.removeItem(at: url.deletingLastPathComponent())
        try Data().write(to: url.deletingLastPathComponent())
        XCTAssertThrowsError(try store.edit { try $0.add(CustomAction(.move)) })
        XCTAssertTrue(store.tree.roots.isEmpty)
    }

    private func temporaryFile() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory.appendingPathComponent("Actions.json")
    }
}
