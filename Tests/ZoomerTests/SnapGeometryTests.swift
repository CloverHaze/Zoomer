import XCTest
@testable import Zoomer

final class SnapGeometryTests: XCTestCase {
    private let display = CGRect(x: -1000, y: -700, width: 1000, height: 700)

    func testAllEightSnapRegions() {
        let positions: [(CGPoint, SnapZone)] = [
            (CGPoint(x: -996, y: -696), .topLeft), (CGPoint(x: -500, y: -698), .top),
            (CGPoint(x: -2, y: -697), .topRight), (CGPoint(x: -998, y: -350), .left),
            (CGPoint(x: -3, y: -350), .right), (CGPoint(x: -998, y: -3), .bottomLeft),
            (CGPoint(x: -500, y: -4), .bottom), (CGPoint(x: -4, y: -4), .bottomRight)
        ]
        for (point, zone) in positions {
            XCTAssertEqual(SnapGeometry.zone(at: point, on: display, neighbors: []), zone)
        }
        XCTAssertNil(SnapGeometry.zone(at: CGPoint(x: -500, y: -300), on: display, neighbors: []))
    }

    func testSharedEdgesUseTheLocalContactRange() {
        let adjacent = CGRect(x: 0, y: -700, width: 1200, height: 350)
        XCTAssertNil(SnapGeometry.zone(at: CGPoint(x: -4, y: -525), on: display, neighbors: [adjacent]))
        XCTAssertNil(SnapGeometry.zone(at: CGPoint(x: -4, y: -695), on: display, neighbors: [adjacent]))
        XCTAssertEqual(SnapGeometry.zone(at: CGPoint(x: -4, y: -140), on: display, neighbors: [adjacent]), .right)
    }

    func testDropZoneAdaptsToAReplacementDisplayAndFiltersOverlap() {
        let savedFrame = CGRect(x: -1000, y: 0, width: 500, height: 600)
        let capturedDisplay = CGRect(x: -1000, y: 0, width: 1000, height: 600)
        let visible = CGRect(x: 100, y: 25, width: 700, height: 500)
        let replacement = SnapDisplay(id: 7, frame: visible, visibleFrame: visible)
        let clear = SavedWindow(frame: savedFrame, displayFrame: capturedDisplay, displayID: 3, isObstructed: false)
        var obstructed = clear
        obstructed.isObstructed = true
        var layout = SavedLayout(unobstructedOnly: true, windows: [clear, obstructed])
        let adapted = SnapGeometry.dropTargets(for: layout, displays: [replacement], preferred: replacement)
        XCTAssertEqual(adapted, [SnapDropTarget(frame: CGRect(x: 100, y: 25, width: 350, height: 500), bounds: visible)])
        layout.adaptToDisplays = false
        let fixed = SnapGeometry.dropTargets(for: layout, displays: [replacement], preferred: replacement)
        XCTAssertEqual(fixed, [SnapDropTarget(frame: CGRect(x: 100, y: 25, width: 500, height: 500), bounds: visible)])
    }

    func testDragRecognitionAndRecoveryAnchor() {
        let start = CGRect(x: 0, y: 30, width: 400, height: 580)
        let translated = start.offsetBy(dx: 10, dy: 60)
        XCTAssertFalse(SnapGeometry.didTranslate(from: start, to: start, along: CGPoint(x: 10, y: 60)))
        XCTAssertTrue(SnapGeometry.didTranslate(from: start, to: translated, along: CGPoint(x: 10, y: 60)))
        XCTAssertFalse(SnapGeometry.didResize(from: start, to: translated))
        XCTAssertTrue(SnapGeometry.didResize(from: start, to: start.insetBy(dx: 10, dy: 0)))
        let previous = CGRect(x: 100, y: 85, width: 600, height: 400)
        XCTAssertEqual(SnapGeometry.restoredFrame(previous, from: start, start: CGPoint(x: 100, y: 40),
                                                  pointer: CGPoint(x: 270, y: 50)),
                       CGRect(x: 120, y: 40, width: 600, height: 400))
    }

    func testSnapAssignmentPersistsAndClearsAfterActionDeletion() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("Actions.json")
        let store = ActionStore(fileURL: url)
        let action = CustomAction(.layout)
        try store.edit { try $0.add(action) }
        try store.editSnap {
            $0.assignments[.top] = .action(action.id)
            $0.ignoreSharedEdges = true
            $0.delay = 0.45
        }
        let loaded = ActionStore(fileURL: url)
        XCTAssertNil(loaded.loadError)
        XCTAssertEqual(loaded.snap.assignments[.top], .action(action.id))
        XCTAssertTrue(loaded.snap.ignoreSharedEdges)
        XCTAssertEqual(loaded.snap.delay, 0.45)
        try loaded.edit { try $0.remove(action.id) }
        XCTAssertNil(ActionStore(fileURL: url).snap.assignments[.top])
    }
}
