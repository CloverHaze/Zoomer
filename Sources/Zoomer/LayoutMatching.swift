import Foundation

enum LayoutMatcher {
    struct Assignment: Equatable {
        let savedIndex: Int
        let currentIndex: Int
    }

    static func match(_ saved: [SavedWindow], to current: [SavedWindow], mode: LayoutMatching) -> [Assignment] {
        if mode == .anyWindowActiveFirst {
            return zip(saved.indices, current.indices).map { Assignment(savedIndex: $0, currentIndex: $1) }
        }
        var assigned = [Int: Int]()
        var available = Set(current.indices)
        func assign(where same: (SavedWindow, SavedWindow) -> Bool) {
            for index in saved.indices where assigned[index] == nil {
                let original = saved[index]
                guard let bundle = original.bundleIdentifier,
                      let target = current.indices.first(where: { candidate in
                          available.contains(candidate) && current[candidate].bundleIdentifier == bundle
                          && same(original, current[candidate])
                      }) else { continue }
                assigned[index] = target
                available.remove(target)
            }
        }
        assign { original, candidate in
            guard let title = original.title, !title.isEmpty else { return false }
            return title == candidate.title
        }
        assign { original, candidate in
            guard let index = original.appWindowIndex else { return false }
            return index == candidate.appWindowIndex
        }
        assign { _, _ in true }
        return assigned.sorted { $0.key < $1.key }.map { Assignment(savedIndex: $0.key, currentIndex: $0.value) }
    }
}

extension SavedLayout {
    var activeWindows: [SavedWindow] { windows.filter(includes) }

    func includes(_ window: SavedWindow) -> Bool {
        !window.isObstructed || (!unobstructedOnly && includesOverlappingWindows)
    }
}
