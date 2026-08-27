import AppKit
import Foundation
import UniformTypeIdentifiers

@MainActor
final class DropImporter {
    private let transientStore: TransientStore

    init(transientStore: TransientStore) {
        self.transientStore = transientStore
    }

    func previewPasteboard(_ pasteboard: NSPasteboard) -> OrbitDropPreview {
        var names: [String] = []
        var paths = Set<String>()
        var sourceURLs: [URL] = []
        var contentTypeIdentifiers: [String] = []
        var containsImages = pasteboard.availableType(from: [.png, .tiff]) != nil
        var containsFolders = false
        let containsText = pasteboard.string(forType: .string) != nil || pasteboard.data(forType: .rtf) != nil

        for item in pasteboard.pasteboardItems ?? [] {
            guard let value = item.string(forType: .fileURL), let url = URL(string: value), url.isFileURL else { continue }
            guard paths.insert(url.standardizedFileURL.path).inserted else { continue }
            names.append(url.lastPathComponent)
            let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
            sourceURLs.append(url)
            contentTypeIdentifiers.append(values?.contentType?.identifier ?? UTType.data.identifier)
            containsFolders = containsFolders || values?.isDirectory == true
            containsImages = containsImages || values?.contentType?.conforms(to: .image) == true
        }

        var count = paths.count
        if count == 0, containsImages {
            count = 1
            contentTypeIdentifiers.append(UTType.image.identifier)
        } else if count == 0, pasteboard.string(forType: .URL) != nil {
            count = 1
            contentTypeIdentifiers.append(UTType.url.identifier)
        } else if count == 0, containsText {
            count = 1
            contentTypeIdentifiers.append(UTType.plainText.identifier)
        }
        return OrbitDropPreview(
            itemCount: count,
            containsImages: containsImages,
            containsFolders: containsFolders,
            containsText: containsText,
            displayNames: Array(names.prefix(3)),
            sourceURLs: sourceURLs,
            contentTypeIdentifiers: contentTypeIdentifiers
        )
    }

    func importPasteboard(_ pasteboard: NSPasteboard) async -> [ShelfItem] {
        var imported: [ShelfItem] = []
        var seenPaths = Set<String>()
        var fileURLs: [URL] = []

        for pasteboardItem in pasteboard.pasteboardItems ?? [] {
            if let value = pasteboardItem.string(forType: .fileURL),
               let url = URL(string: value), url.isFileURL {
                let path = url.standardizedFileURL.path
                guard seenPaths.insert(path).inserted else { continue }
                fileURLs.append(url)
            }
        }

        if let objects = pasteboard.readObjects(forClasses: [NSURL.self], options: nil) as? [URL] {
            for url in objects where url.isFileURL {
                let path = url.standardizedFileURL.path
                guard seenPaths.insert(path).inserted else { continue }
                fileURLs.append(url)
            }
        }
        if !fileURLs.isEmpty {
            return await Task.detached(priority: .userInitiated) {
                fileURLs.compactMap { try? FileReferenceService.makeItem(for: $0) }
            }.value
        }

        let imageTypes: [NSPasteboard.PasteboardType] = [.png, .tiff]
        for type in imageTypes {
            if let data = pasteboard.data(forType: type) {
                do {
                    let ext = type == .png ? "png" : "tiff"
                    let fileURL = try transientStore.store(data: data, suggestedName: "Dropped Image.\(ext)")
                    var item = try FileReferenceService.makeItem(for: fileURL, isTemporary: true)
                    item.kind = .browserImage
                    imported.append(item)
                    return imported
                } catch {
                    Log.dragDrop.error("Could not import image: \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        if let urlString = pasteboard.string(forType: .URL) ?? inferredURLString(from: pasteboard.string(forType: .string)),
           let remoteURL = URL(string: urlString), !remoteURL.isFileURL {
            do {
                let propertyList: [String: Any] = ["URL": remoteURL.absoluteString]
                let data = try PropertyListSerialization.data(fromPropertyList: propertyList, format: .xml, options: 0)
                let fileURL = try transientStore.store(data: data, suggestedName: "\(remoteURL.host ?? "Link").webloc")
                var item = try FileReferenceService.makeItem(for: fileURL, isTemporary: true)
                item.kind = .url
                item.originalURLString = remoteURL.absoluteString
                item.displayName = remoteURL.host ?? remoteURL.absoluteString
                imported.append(item)
                return imported
            } catch {
                Log.dragDrop.error("Could not import URL: \(error.localizedDescription, privacy: .public)")
            }
        }

        if let rtf = pasteboard.data(forType: .rtf),
           let attributed = NSAttributedString(rtf: rtf, documentAttributes: nil) {
            do {
                let fileURL = try transientStore.store(data: rtf, suggestedName: "Text Snippet.rtf")
                var item = try FileReferenceService.makeItem(for: fileURL, isTemporary: true)
                item.kind = .richText
                item.displayName = attributed.string.prefix(36).trimmingCharacters(in: .whitespacesAndNewlines)
                imported.append(item)
                return imported
            } catch {
                Log.dragDrop.error("Could not import rich text: \(error.localizedDescription, privacy: .public)")
            }
        }

        if let text = pasteboard.string(forType: .string), !text.isEmpty {
            do {
                let fileURL = try transientStore.store(text: text)
                var item = try FileReferenceService.makeItem(for: fileURL, isTemporary: true)
                item.kind = .plainText
                item.displayName = text.prefix(36).trimmingCharacters(in: .whitespacesAndNewlines)
                imported.append(item)
            } catch {
                Log.dragDrop.error("Could not import text: \(error.localizedDescription, privacy: .public)")
            }
        }
        return imported
    }

    private func inferredURLString(from string: String?) -> String? {
        guard let string, string.count < 4_096,
              let url = URL(string: string), let scheme = url.scheme,
              ["http", "https", "ftp"].contains(scheme.lowercased()) else { return nil }
        return string
    }
}
