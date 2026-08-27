import Foundation
import UniformTypeIdentifiers

enum FileReferenceError: LocalizedError {
    case unavailable(URL)

    var errorDescription: String? {
        switch self {
        case .unavailable(let url): "The item is unavailable at \(url.lastPathComponent)."
        }
    }
}

enum FileReferenceService {
    static func makeItem(for url: URL, isTemporary: Bool = false) throws -> ShelfItem {
        guard FileManager.default.fileExists(atPath: url.path) else { throw FileReferenceError.unavailable(url) }

        let keys: Set<URLResourceKey> = [
            .isDirectoryKey, .fileSizeKey,
            .creationDateKey, .contentModificationDateKey, .nameKey
        ]
        let values = try url.resourceValues(forKeys: keys)
        let reportedType = try? url.resourceValues(forKeys: [.contentTypeKey]).contentType
        let type = values.isDirectory == true ? .folder : inferredType(for: url.pathExtension, reportedType: reportedType)
        let kind: ShelfItem.Kind
        if values.isDirectory == true {
            kind = .folder
        } else if type.conforms(to: .image) {
            kind = .image
        } else {
            kind = .localFile
        }

        let bookmark = try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: keys,
            relativeTo: nil
        )

        return ShelfItem(
            kind: kind,
            sourceURL: url,
            bookmarkData: bookmark,
            contentTypeIdentifier: type.identifier,
            displayName: values.name ?? url.lastPathComponent,
            fileSize: values.fileSize.map(Int64.init),
            createdAt: values.creationDate,
            modifiedAt: values.contentModificationDate,
            thumbnailCacheKey: url.path,
            availability: .available,
            isTemporary: isTemporary
        )
    }

    static func resolve(_ item: ShelfItem) -> (url: URL?, availability: ShelfItem.Availability) {
        if let bookmark = item.bookmarkData {
            var stale = false
            if let url = try? URL(
                resolvingBookmarkData: bookmark,
                options: [.withSecurityScope, .withoutUI],
                relativeTo: nil,
                bookmarkDataIsStale: &stale
            ), FileManager.default.fileExists(atPath: url.path) {
                return (url, .available)
            }
        }

        if let url = item.sourceURL {
            return FileManager.default.fileExists(atPath: url.path) ? (url, .available) : (nil, .missing)
        }
        return (nil, .missing)
    }

    static func reconcile(_ item: ShelfItem) -> ShelfItem {
        var copy = item
        let result = resolve(item)
        copy.sourceURL = result.url ?? item.sourceURL
        copy.availability = result.availability
        return copy
    }

    private static func inferredType(for extensionValue: String, reportedType: UTType?) -> UTType {
        switch extensionValue.lowercased() {
        case "txt", "text", "md": return .plainText
        case "rtf": return .rtf
        case "html", "htm": return .html
        case "png": return .png
        case "jpg", "jpeg": return .jpeg
        case "heic": return .heic
        case "tif", "tiff": return .tiff
        case "pdf": return .pdf
        case "mov": return .quickTimeMovie
        case "mp4", "m4v": return .mpeg4Movie
        case "zip": return .zip
        default: return UTType(filenameExtension: extensionValue) ?? reportedType ?? .data
        }
    }
}
