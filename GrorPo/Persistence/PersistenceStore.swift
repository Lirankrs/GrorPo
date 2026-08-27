import Foundation

struct ShelfArchive: Codable, Equatable, Sendable {
    var version = 2
    var pinned: [Shelf] = []
    var recent: [Shelf] = []
    var customActions: [CustomAction] = []
    var folderMonitors: [FolderMonitorConfiguration] = []
    var history: [DragHistoryEntry] = []
    var destinations: [DestinationProfile] = []
    var recipes: [WorkflowRecipe] = []
    var suggestions: [AutomationSuggestion] = []
    var smartCollections: [SmartCollection] = []

    private enum CodingKeys: String, CodingKey {
        case version, pinned, recent, customActions, folderMonitors
        case history, destinations, recipes, suggestions, smartCollections
    }

    init(
        version: Int = 2,
        pinned: [Shelf] = [],
        recent: [Shelf] = [],
        customActions: [CustomAction] = [],
        folderMonitors: [FolderMonitorConfiguration] = [],
        history: [DragHistoryEntry] = [],
        destinations: [DestinationProfile] = [],
        recipes: [WorkflowRecipe] = [],
        suggestions: [AutomationSuggestion] = [],
        smartCollections: [SmartCollection] = []
    ) {
        self.version = version
        self.pinned = pinned
        self.recent = recent
        self.customActions = customActions
        self.folderMonitors = folderMonitors
        self.history = history
        self.destinations = destinations
        self.recipes = recipes
        self.suggestions = suggestions
        self.smartCollections = smartCollections
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decodeIfPresent(Int.self, forKey: .version) ?? 1
        pinned = try values.decodeIfPresent([Shelf].self, forKey: .pinned) ?? []
        recent = try values.decodeIfPresent([Shelf].self, forKey: .recent) ?? []
        customActions = try values.decodeIfPresent([CustomAction].self, forKey: .customActions) ?? []
        folderMonitors = try values.decodeIfPresent([FolderMonitorConfiguration].self, forKey: .folderMonitors) ?? []
        history = try values.decodeIfPresent([DragHistoryEntry].self, forKey: .history) ?? []
        destinations = try values.decodeIfPresent([DestinationProfile].self, forKey: .destinations) ?? []
        recipes = try values.decodeIfPresent([WorkflowRecipe].self, forKey: .recipes) ?? []
        suggestions = try values.decodeIfPresent([AutomationSuggestion].self, forKey: .suggestions) ?? []
        smartCollections = try values.decodeIfPresent([SmartCollection].self, forKey: .smartCollections) ?? []
    }
}

actor PersistenceStore {
    private let archiveURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init(baseURL: URL? = nil) {
        let root = baseURL ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("GrorPo", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        archiveURL = root.appendingPathComponent("shelves.json")
        encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
    }

    func load() throws -> ShelfArchive {
        guard FileManager.default.fileExists(atPath: archiveURL.path) else { return ShelfArchive() }
        return try decoder.decode(ShelfArchive.self, from: Data(contentsOf: archiveURL))
    }

    func save(_ archive: ShelfArchive) throws {
        let data = try encoder.encode(archive)
        let temporaryURL = archiveURL.appendingPathExtension("tmp")
        try data.write(to: temporaryURL, options: .atomic)
        if FileManager.default.fileExists(atPath: archiveURL.path) {
            _ = try FileManager.default.replaceItemAt(archiveURL, withItemAt: temporaryURL)
        } else {
            try FileManager.default.moveItem(at: temporaryURL, to: archiveURL)
        }
    }
}
