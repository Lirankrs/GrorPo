import Foundation

enum FilenameUtilities {
    static func sanitized(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\0")
        let cleaned = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Untitled" : cleaned
    }

    static func uniqueURL(in directory: URL, desiredName: String) -> URL {
        let sanitizedName = sanitized(desiredName)
        let original = directory.appendingPathComponent(sanitizedName)
        guard FileManager.default.fileExists(atPath: original.path) else { return original }

        let ext = original.pathExtension
        let stem = original.deletingPathExtension().lastPathComponent
        for index in 2...10_000 {
            let name = ext.isEmpty ? "\(stem) \(index)" : "\(stem) \(index).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !FileManager.default.fileExists(atPath: candidate.path) { return candidate }
        }
        return directory.appendingPathComponent("\(UUID().uuidString)-\(sanitizedName)")
    }
}
