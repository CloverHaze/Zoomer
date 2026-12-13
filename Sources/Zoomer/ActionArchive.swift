import Foundation

struct ActionArchive: Codable, Equatable {
    static let typeIdentifier = "com.zoomer.windowmanager.actions"
    static let fileExtension = "zoomer"
    static let maximumSize = 8 * 1024 * 1024

    private let format: String
    private let version: Int
    let actions: [CustomAction]

    init(actions: [CustomAction]) {
        format = Self.typeIdentifier
        version = 1
        self.actions = actions
    }

    func encoded() throws -> Data {
        try validate()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(self)
        guard data.count <= Self.maximumSize else { throw ArchiveError.tooLarge }
        return data
    }

    static func decode(_ data: Data) throws -> ActionArchive {
        guard data.count <= maximumSize else { throw ArchiveError.tooLarge }
        let archive: ActionArchive
        do {
            archive = try JSONDecoder().decode(ActionArchive.self, from: data)
        } catch {
            throw ArchiveError.invalidFile
        }
        try archive.validate()
        return archive
    }

    private func validate() throws {
        guard format == Self.typeIdentifier, !actions.isEmpty else { throw ArchiveError.invalidFile }
        guard version == 1 else { throw ArchiveError.unsupportedVersion }
        var tree = ActionTree()
        for action in actions { try tree.add(action) }
        try tree.validate()
    }
}

enum ArchiveError: LocalizedError {
    case invalidFile, tooLarge, unsupportedVersion, unavailable

    var errorDescription: String? {
        switch self {
        case .invalidFile: return "Choose a valid Zoomer action archive."
        case .tooLarge: return "Zoomer action archives can be up to 8 MB."
        case .unsupportedVersion: return "This archive was created by a newer version of Zoomer."
        case .unavailable: return "The selected actions are unavailable."
        }
    }
}

struct DeletedAction: Codable, Identifiable {
    var id: UUID { action.id }
    let action: CustomAction
    let parent: UUID?
    let index: Int
    let previousSibling: UUID?
    let nextSibling: UUID?
    let palette: [Int: PaletteSlot]
    let snap: [SnapZone: SnapAssignment]
}
