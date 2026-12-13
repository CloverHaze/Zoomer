import XCTest
@testable import Zoomer

final class AppearanceTests: XCTestCase {
    func testWindowAnimationInterpolatesAndClampsEndpoints() {
        let original = CGRect(x: -200, y: 50, width: 500, height: 200)
        let target = CGRect(x: 300, y: 150, width: 700, height: 500)
        XCTAssertEqual(WindowAnimation.frame(from: original, to: target, progress: -1), original)
        XCTAssertEqual(WindowAnimation.frame(from: original, to: target, progress: 0.5),
                       CGRect(x: 50, y: 100, width: 600, height: 350))
        XCTAssertEqual(WindowAnimation.frame(from: original, to: target, progress: 2), target)
        XCTAssertLessThan(WindowAnimation.frame(from: original, to: target, progress: 0.25).minX, -75)
    }

    func testPresentationModesAndAnimationPreferencePersist() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Actions.json")
        let store = ActionStore(fileURL: url)
        XCTAssertEqual(store.appearance.presentation, .menuBar)
        XCTAssertTrue(store.appearance.animateWindows)
        try store.editAppearance {
            $0.presentation = .both
            $0.animateWindows = false
        }
        let loaded = ActionStore(fileURL: url)
        XCTAssertTrue(loaded.appearance.presentation.showsDock)
        XCTAssertTrue(loaded.appearance.presentation.showsMenuBar)
        XCTAssertFalse(loaded.appearance.animateWindows)
        XCTAssertFalse(AppPresentation.background.showsMenuBar)
        XCTAssertFalse(AppPresentation.background.showsDock)
    }
    func testDisplaySpecificRegionSurvivesAnActionArchive() throws {
        var action = CustomAction(.moveAndResize)
        action.regionTargets = [RegionTarget(id: 7, name: "Secondary Display",
                                             region: CGRect(x: 0.25, y: 0.2, width: 0.5, height: 0.8))]
        let encoded = try ActionArchive(actions: [action]).encoded()
        XCTAssertEqual(try ActionArchive.decode(encoded).actions, [action])
    }
}
