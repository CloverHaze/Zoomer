import Foundation

enum PresetLibrary {
    static func makeActions() -> [CustomAction] {
        let left = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        let right = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        let top = CGRect(x: 0, y: 0, width: 1, height: 0.5)
        let bottom = CGRect(x: 0, y: 0.5, width: 1, height: 0.5)
        let quarters: [PaletteCommand] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
        let quarterRegions = quarters.compactMap(\.region)
        let sidebar = [CGRect(x: 0, y: 0, width: 0.72, height: 1), CGRect(x: 0.72, y: 0, width: 0.28, height: 1)]
        let examples = [
            CustomAction(.useGrid),
            layout("Sidebar", sidebar),
            layout("Left & Right", [left, right]),
            layout("Top & Bottom", [top, bottom]),
            folder("More Examples", [
                CustomAction(.center), CustomAction(.grow), CustomAction(.shrink), CustomAction(.revert)
            ])
        ]
        let tiling = [
            layout("L: Two Up", [left, right]),
            layout("L: Three Up", [left, quarterRegions[1], quarterRegions[3]]),
            layout("L: Four Up", quarterRegions),
            layout("L: Five Up", [
                CGRect(x: 0, y: 0, width: 0.4, height: 1),
                CGRect(x: 0.4, y: 0, width: 0.3, height: 0.5),
                CGRect(x: 0.4, y: 0.5, width: 0.3, height: 0.5),
                CGRect(x: 0.7, y: 0, width: 0.3, height: 0.5),
                CGRect(x: 0.7, y: 0.5, width: 0.3, height: 0.5)
            ]),
            layout("L: Diagonals", [
                CGRect(x: 0, y: 0, width: 0.63, height: 0.67),
                CGRect(x: 0.37, y: 0.33, width: 0.63, height: 0.67)
            ], overlapping: [1])
        ]
        let grids = [grid("Big Cell Grid", 4, 3), grid("Medium Cell Grid", 8, 6),
                     grid("Tiny Cell Grid", 12, 8), grid("Ultra Tiny Cell Grid", 24, 16)]
        let sizing = [640, 800, 1024, 1280].map { width in
            var action = CustomAction(.resize, name: String(width))
            action.configuration = .resize(width: width, height: width * 3 / 4)
            return action
        }
        var thirds = folder("Thirds", ChainPreset.thirds.makeAction().children)
        thirds.shortcut = .key("t")
        let layouts = [layout("Focus & Reference", sidebar), layout("Two Columns", [left, right]),
                       layout("Four Windows", quarterRegions)]
        return [
            folder("Examples", examples), folder("Tiling", tiling),
            folder("Quarters", zip(quarters, quarterRegions).map { region($0.title, $1) }),
            folder("Grids", grids), folder("Layouts", layouts), folder("Sizing", sizing),
            folder("Chains", ChainPreset.allCases.map { $0.makeAction() }), thirds
        ]
    }

    private static func folder(_ name: String, _ children: [CustomAction]) -> CustomAction {
        var action = CustomAction(.folder, name: name)
        action.children = children
        return action
    }

    private static func region(_ name: String, _ frame: CGRect) -> CustomAction {
        var action = CustomAction(.moveAndResize, name: name)
        action.configuration = .moveAndResize(region: frame)
        return action
    }

    private static func grid(_ name: String, _ columns: Int, _ rows: Int) -> CustomAction {
        var action = CustomAction(.useGrid, name: name)
        action.configuration = .useGrid(landscape: GridSize(columns: columns, rows: rows),
                                        portrait: GridSize(columns: rows, rows: columns))
        return action
    }

    private static func layout(_ name: String, _ regions: [CGRect], overlapping: Set<Int> = []) -> CustomAction {
        let display = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let windows = regions.enumerated().map { index, region in
            SavedWindow(frame: WindowGeometry.resolve(region, in: display), displayFrame: display, displayID: 0,
                        bundleIdentifier: nil, title: nil, appWindowIndex: nil, isObstructed: overlapping.contains(index))
        }
        var action = CustomAction(.layout, name: name)
        action.configuration = .layout(SavedLayout(matching: .anyWindowActiveFirst, windows: windows))
        return action
    }
}
