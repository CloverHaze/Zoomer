import XCTest
@testable import Zoomer

final class AdvancedActionsTests: XCTestCase {
    func testGridCoversWholeCellsAndAcceptsReverseDrag() {
        let bounds = CGRect(x: 40, y: 20, width: 800, height: 600)
        let a = CGPoint(x: 610, y: 490)
        let b = CGPoint(x: 305, y: 250)
        let grid = GridSize(columns: 4, rows: 3)
        let expected = CGRect(x: 240, y: 220, width: 400, height: 400)
        XCTAssertEqual(GridGeometry.selection(from: a, to: b, in: bounds, grid: grid), expected)
        XCTAssertEqual(GridGeometry.selection(from: b, to: a, in: bounds, grid: grid), expected)
    }

    func testGridClickClampsOuterEdgeToLastCell() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 160)
        let corner = CGPoint(x: 410, y: 170)
        XCTAssertEqual(GridGeometry.selection(from: corner, to: corner, in: bounds, grid: GridSize(columns: 3, rows: 2)),
                       CGRect(x: 200, y: 80, width: 100, height: 80))
    }

    func testLoopScopeAndSuccessControlProgress() {
        let chain = UUID()
        let actions = [UUID(), UUID(), UUID()]
        var progress = ChainProgress<String>()
        let first = progress.begin(chain: chain, window: "first", scope: .perWindow, actions: actions)!
        XCTAssertEqual(first.1, 0)
        XCTAssertNil(progress.begin(chain: chain, window: "first", scope: .perWindow, actions: actions))
        progress.end(first.0, index: first.1, actions: actions, succeeded: true)
        let second = progress.begin(chain: chain, window: "first", scope: .perWindow, actions: actions)!
        XCTAssertEqual(second.1, 1)
        progress.end(second.0, index: second.1, actions: actions, succeeded: false)
        XCTAssertEqual(progress.begin(chain: chain, window: "first", scope: .perWindow, actions: actions)?.1, 1)
        XCTAssertEqual(progress.begin(chain: chain, window: "second", scope: .perWindow, actions: actions)?.1, 0)

        let shared = progress.begin(chain: chain, window: "first", scope: .global, actions: actions)!
        progress.end(shared.0, index: shared.1, actions: actions, succeeded: true)
        XCTAssertEqual(progress.begin(chain: chain, window: "second", scope: .global, actions: actions)?.1, 1)
    }

    func testCombinedChainBatchesPlacementsAndKeepsInteractiveStep() {
        let grid = CustomAction(.useGrid)
        let last = CustomAction(.center)
        let recipe = ChainPreset.moveAndResize.makeAction()
        let segments = CombinedChain.segments(for: [recipe, grid, last])
        XCTAssertEqual(segments.count, 3)
        guard case let .placement(batch) = segments[0],
              case let .standalone(interactive) = segments[1],
              case let .placement(tail) = segments[2] else {
            return XCTFail("Expected placement operations on both sides of the grid step")
        }
        XCTAssertEqual(batch.map(\.kind), [.move, .resize])
        XCTAssertEqual(interactive.id, grid.id)
        XCTAssertEqual(tail.map(\.id), [last.id])
        XCTAssertEqual(ChainPreset.thirds.makeAction().children.count, 3)
    }

    func testLayoutMatchesExactTitlesBeforeIndexFallback() {
        let saved = [window("Terminal", "Missing", index: 0),
                     window("Terminal", "Exact", index: 1),
                     window("Finder", "Documents", index: 0)]
        let current = [window("Terminal", "Exact", index: 0),
                       window("Finder", "Desktop", index: 0),
                       window("Terminal", "Other", index: 1)]
        XCTAssertEqual(LayoutMatcher.match(saved, to: current, mode: .appSpecific), [
            .init(savedIndex: 0, currentIndex: 2),
            .init(savedIndex: 1, currentIndex: 0),
            .init(savedIndex: 2, currentIndex: 1)
        ])
        XCTAssertEqual(LayoutMatcher.match(saved, to: current, mode: .anyWindowActiveFirst), [
            .init(savedIndex: 0, currentIndex: 0),
            .init(savedIndex: 1, currentIndex: 1),
            .init(savedIndex: 2, currentIndex: 2)
        ])
    }

    private func window(_ bundle: String, _ title: String, index: Int) -> SavedWindow {
        SavedWindow(frame: CGRect(x: 30, y: 10, width: 80, height: 90),
                    displayFrame: CGRect(x: 0, y: 0, width: 200, height: 120), displayID: 1,
                    bundleIdentifier: bundle, title: title, appWindowIndex: index, isObstructed: false)
    }
}
