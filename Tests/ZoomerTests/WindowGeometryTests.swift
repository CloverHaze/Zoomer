import XCTest
@testable import Zoomer

final class WindowGeometryTests: XCTestCase {
    func testFlipUsesPrimaryTopForDisplayAboveAndLeft() {
        let appKit = CGRect(x: -800, y: 900, width: 800, height: 600)
        let ax = WindowGeometry.flip(appKit, primaryTop: 900)
        XCTAssertEqual(ax, CGRect(x: -800, y: -600, width: 800, height: 600))
        XCTAssertEqual(WindowGeometry.flip(ax, primaryTop: 900), appKit)
    }

    func testQuartersMeetOnOddSizedDisplay() {
        let visible = CGRect(x: -1001, y: 25, width: 1001, height: 701)
        let topLeft = WindowGeometry.zone(in: visible, columns: 2, rows: 2, x: 0, y: 0)
        let bottomRight = WindowGeometry.zone(in: visible, columns: 2, rows: 2, x: 1, y: 1)
        XCTAssertEqual(topLeft.maxX, bottomRight.minX)
        XCTAssertEqual(topLeft.maxY, bottomRight.minY)
        XCTAssertEqual(topLeft.union(bottomRight), visible)
    }

    func testThirdsCoverDisplayWithoutGaps() {
        let visible = CGRect(x: 0, y: 24, width: 1000, height: 700)
        let thirds = (0..<3).map { WindowGeometry.zone(in: visible, columns: 3, rows: 1, x: $0, y: 0) }
        XCTAssertEqual(thirds[0].maxX, thirds[1].minX)
        XCTAssertEqual(thirds[1].maxX, thirds[2].minX)
        XCTAssertEqual(thirds.reduce(.null) { $0.union($1) }, visible)
    }

    func testFitKeepsOversizeWindowOriginReachable() {
        let visible = CGRect(x: -800, y: 25, width: 800, height: 600)
        let window = CGRect(x: 100, y: -20, width: 900, height: 100)
        XCTAssertEqual(WindowGeometry.fit(window, in: visible),
                       CGRect(x: -800, y: 25, width: 900, height: 100))
    }
}
