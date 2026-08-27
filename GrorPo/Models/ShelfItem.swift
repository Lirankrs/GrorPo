import Foundation
import UniformTypeIdentifiers

struct ShelfItem: Identifiable, Codable, Hashable, Sendable {
    enum Kind: String, Codable, CaseIterable, Sendable {
        case localFile
        case folder
        case image
        case url
        case browserImage
        case plainText
        case richText
    }

    enum Availability: String, Codable, Sendable {
        case available
        case missing
        case permissionRequired
        case volumeDisconnected
        case loading
    }

    var id: UUID
    var kind: Kind
    var sourceURL: URL?
    var bookmarkData: Data?
    var contentTypeIdentifier: String
    var displayName: String
    var fileSize: Int64?
    var createdAt: Date?
    var modifiedAt: Date?
    var thumbnailCacheKey: String?
    var availability: Availability
    var isTemporary: Bool
    var originalURLString: String?

    init(
        id: UUID = UUID(),
        kind: Kind,
        sourceURL: URL? = nil,
        bookmarkData: Data? = nil,
        contentTypeIdentifier: String = UTType.data.identifier,
        displayName: String,
        fileSize: Int64? = nil,
        createdAt: Date? = nil,
        modifiedAt: Date? = nil,
        thumbnailCacheKey: String? = nil,
        availability: Availability = .available,
        isTemporary: Bool = false,
        originalURLString: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.sourceURL = sourceURL
        self.bookmarkData = bookmarkData
        self.contentTypeIdentifier = contentTypeIdentifier
        self.displayName = displayName
        self.fileSize = fileSize
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.thumbnailCacheKey = thumbnailCacheKey
        self.availability = availability
        self.isTemporary = isTemporary
        self.originalURLString = originalURLString
    }

    var contentType: UTType { UTType(contentTypeIdentifier) ?? .data }

    var isFileBacked: Bool { sourceURL != nil || bookmarkData != nil }
}
