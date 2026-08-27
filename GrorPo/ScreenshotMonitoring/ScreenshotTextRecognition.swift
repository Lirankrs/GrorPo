import Foundation

enum ScreenshotTextNoteError: LocalizedError {
    case appUnavailable
    case emptyNote

    var errorDescription: String? {
        switch self {
        case .appUnavailable: "GrorPo is no longer available."
        case .emptyNote: "Write something before adding this Note to a Pocket."
        }
    }
}

enum ScreenshotTextRecognition {
    static func normalized(_ rawText: String) -> String {
        let standardized = rawText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines: [String] = []
        var previousLineWasEmpty = true

        for rawLine in standardized.components(separatedBy: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty {
                if !previousLineWasEmpty { lines.append("") }
                previousLineWasEmpty = true
            } else {
                lines.append(line)
                previousLineWasEmpty = false
            }
        }
        while lines.last?.isEmpty == true { lines.removeLast() }
        return lines.joined(separator: "\n")
    }

    static func isMeaningful(_ text: String, minimumAlphanumericCharacters: Int = 3) -> Bool {
        guard minimumAlphanumericCharacters > 0 else { return true }
        var count = 0
        for scalar in text.unicodeScalars where CharacterSet.alphanumerics.contains(scalar) {
            count += 1
            if count >= minimumAlphanumericCharacters { return true }
        }
        return false
    }

    static func noteTitle(from text: String) -> String {
        guard let firstLine = normalized(text).split(separator: "\n").first else {
            return "Screenshot Note"
        }
        let title = String(firstLine).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return "Screenshot Note" }
        return title.count > 48 ? String(title.prefix(47)) + "…" : title
    }
}
