import Foundation

struct ShelfPoint: Codable, Hashable, Sendable {
    var x: Double
    var y: Double
}

enum ShelfAccent: String, Codable, CaseIterable, Identifiable, Sendable {
    case neutral, blue, purple, pink, orange, green
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

enum ShelfDockEdge: String, Codable, CaseIterable, Sendable {
    case left, right
}

struct Shelf: Identifiable, Codable, Hashable, Sendable {
    var id: UUID
    var createdAt: Date
    var updatedAt: Date
    var title: String
    var accentStyle: ShelfAccent
    var position: ShelfPoint
    var screenIdentifier: String?
    var isPinned: Bool
    var isDocked: Bool
    var dockEdge: ShelfDockEdge?
    var items: [ShelfItem]
    var lastOpenedAt: Date
    var shouldRemainOpenAfterOutboundDrag: Bool
    var purpose: String?
    var tags: [String]
    var isPrivate: Bool
    var isParked: Bool
    var expiresAt: Date?
    var sourceBundleIdentifier: String?

    init(
        id: UUID = UUID(),
        createdAt: Date = .now,
        updatedAt: Date = .now,
        title: String = "New Pocket",
        accentStyle: ShelfAccent = .neutral,
        position: ShelfPoint,
        screenIdentifier: String? = nil,
        isPinned: Bool = false,
        isDocked: Bool = false,
        dockEdge: ShelfDockEdge? = nil,
        items: [ShelfItem] = [],
        lastOpenedAt: Date = .now,
        shouldRemainOpenAfterOutboundDrag: Bool = false,
        purpose: String? = nil,
        tags: [String] = [],
        isPrivate: Bool = false,
        isParked: Bool = false,
        expiresAt: Date? = nil,
        sourceBundleIdentifier: String? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.title = title
        self.accentStyle = accentStyle
        self.position = position
        self.screenIdentifier = screenIdentifier
        self.isPinned = isPinned
        self.isDocked = isDocked
        self.dockEdge = dockEdge
        self.items = items
        self.lastOpenedAt = lastOpenedAt
        self.shouldRemainOpenAfterOutboundDrag = shouldRemainOpenAfterOutboundDrag
        self.purpose = purpose
        self.tags = tags
        self.isPrivate = isPrivate
        self.isParked = isParked
        self.expiresAt = expiresAt
        self.sourceBundleIdentifier = sourceBundleIdentifier
    }

    var displayTitle: String {
        guard ["New Shelf", "New Pocket"].contains(title) else { return title }
        if items.isEmpty { return title }
        if items.count == 1 { return items[0].displayName }
        return "\(items.count) Items"
    }

    var isExpired: Bool { expiresAt.map { $0 <= .now } ?? false }

    private enum CodingKeys: String, CodingKey {
        case id, createdAt, updatedAt, title, accentStyle, position, screenIdentifier
        case isPinned, isDocked, dockEdge, items, lastOpenedAt, shouldRemainOpenAfterOutboundDrag
        case purpose, tags, isPrivate, isParked, expiresAt, sourceBundleIdentifier
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        updatedAt = try values.decode(Date.self, forKey: .updatedAt)
        title = try values.decode(String.self, forKey: .title)
        accentStyle = try values.decode(ShelfAccent.self, forKey: .accentStyle)
        position = try values.decode(ShelfPoint.self, forKey: .position)
        screenIdentifier = try values.decodeIfPresent(String.self, forKey: .screenIdentifier)
        isPinned = try values.decode(Bool.self, forKey: .isPinned)
        isDocked = try values.decode(Bool.self, forKey: .isDocked)
        dockEdge = try values.decodeIfPresent(ShelfDockEdge.self, forKey: .dockEdge)
        items = try values.decode([ShelfItem].self, forKey: .items)
        lastOpenedAt = try values.decode(Date.self, forKey: .lastOpenedAt)
        shouldRemainOpenAfterOutboundDrag = try values.decode(Bool.self, forKey: .shouldRemainOpenAfterOutboundDrag)
        purpose = try values.decodeIfPresent(String.self, forKey: .purpose)
        tags = try values.decodeIfPresent([String].self, forKey: .tags) ?? []
        isPrivate = try values.decodeIfPresent(Bool.self, forKey: .isPrivate) ?? false
        isParked = try values.decodeIfPresent(Bool.self, forKey: .isParked) ?? false
        expiresAt = try values.decodeIfPresent(Date.self, forKey: .expiresAt)
        sourceBundleIdentifier = try values.decodeIfPresent(String.self, forKey: .sourceBundleIdentifier)
    }
}
