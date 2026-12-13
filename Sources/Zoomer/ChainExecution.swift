import Foundation

enum ChainPreset: String, CaseIterable {
    case moveAndResize = "Move 100px and resize"
    case thirds = "Thirds"

    func makeAction() -> CustomAction {
        var chain = CustomAction(.chain, name: rawValue)
        switch self {
        case .moveAndResize:
            var move = CustomAction(.move, name: "Move Right")
            move.configuration = .move(dx: 100, dy: 0)
            let resize = CustomAction(.resize, name: "Resize from Top Left")
            chain.children = [move, resize]
        case .thirds:
            chain.configuration = .chain(mode: .loop, scope: .perWindow)
            let names = ["Left third", "Center third", "Right third"]
            chain.children = names.enumerated().map { index, title in
                var action = CustomAction(.moveAndResize, name: title)
                action.configuration = .moveAndResize(region: CGRect(x: Double(index) / 3, y: 0, width: 1.0 / 3, height: 1))
                return action
            }
        }
        return chain
    }
}

struct ChainProgress<Window: Hashable> {
    struct Key: Hashable {
        let chain: UUID
        let window: Window?
    }

    private struct Position {
        var next: Int
        var actions: [UUID]
    }

    private var offsets: [Key: Position] = [:]
    private var inProgress: Set<Key> = []

    mutating func begin(chain: UUID, window: Window, scope: ChainScope, actions: [UUID]) -> (Key, Int)? {
        guard !actions.isEmpty else { return nil }
        let key = Key(chain: chain, window: scope == .perWindow ? window : nil)
        guard inProgress.insert(key).inserted else { return nil }
        let index = (offsets[key]?.actions == actions ? offsets[key]?.next : nil) ?? 0
        return (key, index)
    }

    mutating func end(_ key: Key, index: Int, actions: [UUID], succeeded: Bool) {
        inProgress.remove(key)
        guard succeeded, !actions.isEmpty else { return }
        offsets[key] = Position(next: (index + 1) % actions.count, actions: actions)
        if offsets.count > 512, let other = offsets.keys.first(where: { $0 != key }) { offsets[other] = nil }
    }

    mutating func reset() {
        offsets.removeAll()
        inProgress.removeAll()
    }
}

enum CombinedChain {
    enum Segment {
        case placement([CustomAction])
        case standalone(CustomAction)
    }

    static func segments(for actions: [CustomAction]) -> [Segment] {
        var segments: [Segment] = []
        var pending: [CustomAction] = []
        func append(_ actions: [CustomAction]) {
            for action in actions {
                switch action.configuration {
                case .menuHeader, .menuSeparator:
                    continue
                case .folder, .chain(mode: .combined, scope: _):
                    append(action.children)
                case .move, .resize, .moveAndResize, .moveToEdge, .moveToDisplay, .center, .grow, .shrink:
                    pending.append(action)
                default:
                    if !pending.isEmpty { segments.append(.placement(pending)); pending.removeAll() }
                    segments.append(.standalone(action))
                }
            }
        }
        append(actions)
        if !pending.isEmpty { segments.append(.placement(pending)) }
        return segments
    }
}
