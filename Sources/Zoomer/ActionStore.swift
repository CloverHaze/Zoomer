import Foundation

struct ActionTree: Codable, Equatable {
    struct Location: Equatable {
        let parent: UUID?
        let index: Int
    }

    private(set) var roots: [CustomAction] = []

    func action(_ id: UUID) -> CustomAction? {
        Self.find(id, in: roots)
    }

    func selectedActions(_ ids: Set<UUID>) -> [CustomAction] {
        func visit(_ actions: [CustomAction]) -> [CustomAction] {
            actions.flatMap { ids.contains($0.id) ? [$0] : visit($0.children) }
        }
        return visit(roots)
    }

    func location(of id: UUID) -> Location? {
        Self.location(of: id, in: roots, parent: nil)
    }

    mutating func add(_ action: CustomAction, to parent: UUID? = nil, at index: Int? = nil) throws {
        guard self.action(action.id) == nil,
              parent == nil || parent.flatMap(self.action)?.kind.acceptsChildren == true else {
            throw ActionStoreError.invalidTree
        }
        _ = Self.withChildren(of: parent, in: &roots) { items in
            items.insert(action, at: min(max(0, index ?? items.count), items.count))
        }
    }

    mutating func replace(_ action: CustomAction) throws {
        guard let location = location(of: action.id) else { throw ActionStoreError.invalidTree }
        _ = Self.withChildren(of: location.parent, in: &roots) { items in
            items[location.index] = action
        }
    }

    @discardableResult
    mutating func remove(_ id: UUID) throws -> CustomAction {
        guard let location = location(of: id),
              let removed = Self.withChildren(of: location.parent, in: &roots, {
                  $0.remove(at: location.index)
              }) else { throw ActionStoreError.invalidTree }
        return removed
    }

    func canMove(_ id: UUID, to parent: UUID?) -> Bool {
        guard let item = action(id) else { return false }
        guard let parent else { return true }
        return parent != id && action(parent)?.kind.acceptsChildren == true &&
            Self.find(parent, in: item.children) == nil
    }

    mutating func move(_ id: UUID, to parent: UUID?, at index: Int?) throws {
        guard canMove(id, to: parent), let source = location(of: id) else {
            throw ActionStoreError.invalidTree
        }
        let adjusted = index.map { source.parent == parent && source.index < $0 ? $0 - 1 : $0 }
        let item = try remove(id)
        try add(item, to: parent, at: adjusted)
    }

    func validate() throws {
        var ids = Set<UUID>()
        func check(_ actions: [CustomAction]) throws {
            for action in actions {
                guard ids.insert(action.id).inserted,
                      action.kind.acceptsChildren || action.children.isEmpty else {
                    throw ActionStoreError.invalidTree
                }
                try check(action.children)
            }
        }
        try check(roots)
    }

    private static func find(_ id: UUID, in actions: [CustomAction]) -> CustomAction? {
        for action in actions {
            if action.id == id { return action }
            if let child = find(id, in: action.children) { return child }
        }
        return nil
    }

    private static func location(of id: UUID, in actions: [CustomAction], parent: UUID?) -> Location? {
        for (index, action) in actions.enumerated() {
            if action.id == id { return Location(parent: parent, index: index) }
            if let child = location(of: id, in: action.children, parent: action.id) { return child }
        }
        return nil
    }

    private static func withChildren<Result>(of parent: UUID?, in actions: inout [CustomAction],
                                             _ edit: (inout [CustomAction]) -> Result) -> Result? {
        guard let parent else { return edit(&actions) }
        for index in actions.indices {
            if actions[index].id == parent { return edit(&actions[index].children) }
            if let result = withChildren(of: parent, in: &actions[index].children, edit) { return result }
        }
        return nil
    }
}

enum ActionStoreError: LocalizedError {
    case invalidTree
    case unsupportedVersion
    case unreadableFile(URL, Error)

    var errorDescription: String? {
        switch self {
        case .invalidTree: return "This change would leave the action tree in an invalid state."
        case .unsupportedVersion: return "This action library requires a newer version of Zoomer."
        case let .unreadableFile(url, cause):
            return "Zoomer couldn’t read \(url.path). \(cause.localizedDescription)"
        }
    }
}

final class ActionStore {
    private struct Document: Codable {
        let version: Int
        let tree: ActionTree
        let palette: PaletteSettings?
        let snap: SnapSettings?
        let input: InputPreferences?
        let appearance: AppearanceSettings?
        let deleted: [DeletedAction]?
        let installedPresets: Bool?
    }

    private struct VersionHeader: Decodable { let version: Int }

    private let fileURL: URL
    private(set) var tree = ActionTree()
    private(set) var palette = PaletteSettings()
    private(set) var snap = SnapSettings()
    private(set) var input = InputPreferences()
    private(set) var appearance = AppearanceSettings()
    private(set) var recentlyDeleted: [DeletedAction] = []
    private var installedPresets = false
    private(set) var loadError: Error?

    convenience init() {
        let applicationSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        self.init(fileURL: applicationSupport.appendingPathComponent("Zoomer/Actions.json"), installPresets: true)
    }

    init(fileURL: URL, installPresets: Bool = false) {
        self.fileURL = fileURL
        do {
            let data = try Data(contentsOf: fileURL)
            let decoder = JSONDecoder()
            guard try decoder.decode(VersionHeader.self, from: data).version == 1 else {
                throw ActionStoreError.unsupportedVersion
            }
            let document = try decoder.decode(Document.self, from: data)
            try document.tree.validate()
            var preferences = document.palette ?? PaletteSettings()
            try preferences.validate()
            preferences.removeMissingActions { document.tree.action($0) != nil }
            tree = document.tree
            palette = preferences
            var snapPreferences = document.snap ?? SnapSettings()
            snapPreferences.removeMissingActions { document.tree.action($0) != nil }
            snap = snapPreferences
            input = document.input ?? InputPreferences()
            appearance = document.appearance ?? AppearanceSettings()
            recentlyDeleted = document.deleted ?? []
            installedPresets = document.installedPresets ?? false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Start with an empty library on first launch.
        } catch {
            loadError = ActionStoreError.unreadableFile(fileURL, error)
        }
        if installPresets, loadError == nil, !installedPresets {
            do {
                var candidate = tree
                let existing = Set(tree.roots.map { $0.title })
                for action in PresetLibrary.makeActions() where !existing.contains(action.title) {
                    try candidate.add(action)
                }
                try save(tree: candidate, palette: palette, snap: snap, installedPresets: true)
            } catch {
                loadError = error
            }
        }
    }

    @discardableResult
    func edit<Result>(_ edit: (inout ActionTree) throws -> Result) throws -> Result {
        if let loadError { throw loadError }
        var candidate = tree
        let result = try edit(&candidate)
        guard candidate != tree else { return result }
        try candidate.validate()
        var preferences = palette
        preferences.removeMissingActions { candidate.action($0) != nil }
        var snapPreferences = snap
        snapPreferences.removeMissingActions { candidate.action($0) != nil }
        try save(tree: candidate, palette: preferences, snap: snapPreferences)
        return result
    }

    func editPalette(_ edit: (inout PaletteSettings) throws -> Void) throws {
        if let loadError { throw loadError }
        var candidate = palette
        try edit(&candidate)
        guard candidate != palette else { return }
        try candidate.validate()
        try save(tree: tree, palette: candidate, snap: snap)
    }

    func editSnap(_ edit: (inout SnapSettings) -> Void) throws {
        if let loadError { throw loadError }
        var candidate = snap
        edit(&candidate)
        guard candidate != snap else { return }
        try save(tree: tree, palette: palette, snap: candidate)
    }

    func editInput(_ edit: (inout InputPreferences) -> Void) throws {
        if let loadError { throw loadError }
        var candidate = input
        edit(&candidate)
        guard candidate != input else { return }
        try save(tree: tree, palette: palette, snap: snap, input: candidate)
    }

    func editAppearance(_ edit: (inout AppearanceSettings) -> Void) throws {
        if let loadError { throw loadError }
        var candidate = appearance
        edit(&candidate)
        guard candidate != appearance else { return }
        try save(tree: tree, palette: palette, snap: snap, appearance: candidate)
    }

    func importActions(_ actions: [CustomAction], into parent: UUID? = nil, at index: Int? = nil) throws -> [UUID] {
        var occupied = Set<String>()
        func register(_ actions: [CustomAction]) {
            for action in actions {
                if let key = shortcutKey(action.shortcut) { occupied.insert(key) }
                register(action.children)
            }
        }
        register(tree.roots)
        func copy(_ action: CustomAction) -> CustomAction {
            var result = action
            result.id = UUID()
            if let key = shortcutKey(action.shortcut), !occupied.insert(key).inserted { result.shortcut = nil }
            result.children = action.children.map(copy)
            return result
        }
        let fresh = actions.map(copy)
        return try edit { tree in
            for (offset, action) in fresh.enumerated() {
                try tree.add(action, to: parent, at: index.map { $0 + offset })
            }
            return fresh.map(\.id)
        }
    }

    private func shortcutKey(_ shortcut: ActionShortcut?) -> String? {
        switch shortcut {
        case let .key(key): return "key:" + key.lowercased()
        case let .hotKey(key, modifiers):
            return Set(modifiers).map(\.rawValue).sorted().joined(separator: "+") + ":" + key.lowercased()
        case nil: return nil
        }
    }

    func deleteActions(_ ids: Set<UUID>) throws {
        if let loadError { throw loadError }
        let actions = tree.selectedActions(ids)
        guard !actions.isEmpty else { throw ArchiveError.unavailable }
        var candidate = tree
        var removed: [DeletedAction] = []
        for action in actions {
            guard let location = tree.location(of: action.id) else { throw ArchiveError.unavailable }
            _ = try candidate.remove(action.id)
            let oldPalette = palette.slots.filter { _, slot in
                if case let .action(id) = slot { return contains(id, in: action) }
                return false
            }
            let oldSnap = snap.assignments.filter { _, assignment in
                if case let .action(id) = assignment { return contains(id, in: action) }
                return false
            }
            let siblings = location.parent.flatMap { tree.action($0)?.children } ?? tree.roots
            let previousSibling = siblings.indices.contains(location.index - 1) ? siblings[location.index - 1].id : nil
            let nextSibling = siblings.indices.contains(location.index + 1) ? siblings[location.index + 1].id : nil
            removed.append(DeletedAction(action: action, parent: location.parent, index: location.index,
                                         previousSibling: previousSibling, nextSibling: nextSibling,
                                         palette: oldPalette, snap: oldSnap))
        }
        var newPalette = palette
        newPalette.removeMissingActions { candidate.action($0) != nil }
        var newSnap = snap
        newSnap.removeMissingActions { candidate.action($0) != nil }
        try save(tree: candidate, palette: newPalette, snap: newSnap, deleted: removed + recentlyDeleted)
    }

    func restoreDeleted(_ id: UUID) throws {
        if let loadError { throw loadError }
        guard let record = recentlyDeleted.first(where: { $0.id == id }) else { throw ArchiveError.unavailable }
        var candidate = tree
        let parent = record.parent.flatMap { candidate.action($0)?.kind.acceptsChildren == true ? $0 : nil }
        let next = record.nextSibling.flatMap { candidate.location(of: $0) }
        let previous = record.previousSibling.flatMap { candidate.location(of: $0) }
        let index: Int
        if let next, next.parent == parent { index = next.index }
        else if let previous, previous.parent == parent { index = previous.index + 1 }
        else { index = record.index }
        try candidate.add(record.action, to: parent, at: index)
        try candidate.validate()
        var newPalette = palette
        for (index, slot) in record.palette where newPalette.slots[index] == nil {
            try? newPalette.assign(slot, at: index)
        }
        var newSnap = snap
        for (zone, action) in record.snap where newSnap.assignments[zone] == nil {
            newSnap.assignments[zone] = action
        }
        try save(tree: candidate, palette: newPalette, snap: newSnap, deleted: recentlyDeleted.filter { $0.id != id })
    }

    private func contains(_ id: UUID, in node: CustomAction) -> Bool {
        node.id == id || node.children.contains { contains(id, in: $0) }
    }

    private func save(tree: ActionTree, palette: PaletteSettings, snap: SnapSettings,
                      input newInput: InputPreferences? = nil, appearance newAppearance: AppearanceSettings? = nil,
                      deleted newDeleted: [DeletedAction]? = nil, installedPresets newInstalledPresets: Bool? = nil) throws {
        let input = newInput ?? self.input
        let appearance = newAppearance ?? self.appearance
        let deleted = newDeleted ?? recentlyDeleted
        let installedPresets = newInstalledPresets ?? self.installedPresets
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(Document(version: 1, tree: tree, palette: palette, snap: snap, input: input,
                                               appearance: appearance, deleted: deleted, installedPresets: installedPresets))
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        try data.write(to: fileURL, options: .atomic)
        self.tree = tree
        self.palette = palette
        self.snap = snap
        self.input = input
        self.appearance = appearance
        self.recentlyDeleted = deleted
        self.installedPresets = installedPresets
    }
}
