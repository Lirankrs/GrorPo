import AppKit
import Foundation

final class TransientStore: @unchecked Sendable {
    let rootURL: URL

    init(baseURL: URL? = nil) {
        let base = baseURL ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        rootURL = base.appendingPathComponent("GrorPo/Transient", isDirectory: true)
        try? FileManager.default.createDirectory(at: rootURL, withIntermediateDirectories: true)
    }

    func store(data: Data, suggestedName: String) throws -> URL {
        let safeName = FilenameUtilities.sanitized(suggestedName)
        let destination = FilenameUtilities.uniqueURL(in: rootURL, desiredName: safeName)
        try data.write(to: destination, options: .atomic)
        return destination
    }

    func store(text: String, richText: Bool = false) throws -> URL {
        let ext = richText ? "rtf" : "txt"
        let name = "Snippet-\(UUID().uuidString.prefix(8)).\(ext)"
        let data: Data
        if richText {
            let attributed = NSAttributedString(string: text)
            data = try attributed.data(
                from: NSRange(location: 0, length: attributed.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            )
        } else {
            data = Data(text.utf8)
        }
        return try store(data: data, suggestedName: name)
    }

    func removeIfTemporary(_ item: ShelfItem) {
        guard item.isTemporary, let url = item.sourceURL, url.path.hasPrefix(rootURL.path) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    func removeOrphans(referencedURLs: Set<URL>) {
        guard let files = try? FileManager.default.contentsOfDirectory(at: rootURL, includingPropertiesForKeys: nil) else { return }
        for file in files where !referencedURLs.contains(file) {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
