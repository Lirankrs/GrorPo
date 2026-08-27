import AppKit
import Foundation

enum OCRActionKind: String, Sendable {
    case openLink
    case composeEmail
    case copyPhone
    case openInMaps
    case addToCalendar
    case copyTableCSV
    case copyCode

    var title: String {
        switch self {
        case .openLink: "Open Link"
        case .composeEmail: "New Email"
        case .copyPhone: "Copy Phone"
        case .openInMaps: "Open in Maps"
        case .addToCalendar: "Add Event"
        case .copyTableCSV: "Copy as CSV"
        case .copyCode: "Copy Code"
        }
    }

    var symbol: String {
        switch self {
        case .openLink: "safari"
        case .composeEmail: "envelope"
        case .copyPhone: "phone"
        case .openInMaps: "map"
        case .addToCalendar: "calendar.badge.plus"
        case .copyTableCSV: "tablecells"
        case .copyCode: "chevron.left.forwardslash.chevron.right"
        }
    }
}

struct OCRAction: Identifiable, Hashable, Sendable {
    let kind: OCRActionKind
    let payload: String
    let detail: String
    let date: Date?
    let duration: TimeInterval

    init(
        kind: OCRActionKind,
        payload: String,
        detail: String,
        date: Date? = nil,
        duration: TimeInterval = 3_600
    ) {
        self.kind = kind
        self.payload = payload
        self.detail = detail
        self.date = date
        self.duration = duration
    }

    var id: String { "\(kind.rawValue)-\(payload)-\(date?.timeIntervalSince1970 ?? 0)" }
}

enum OCRActionDetector {
    static func actions(in text: String) -> [OCRAction] {
        guard ScreenshotTextRecognition.isMeaningful(text) else { return [] }
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        let types = NSTextCheckingResult.CheckingType.link.rawValue
            | NSTextCheckingResult.CheckingType.phoneNumber.rawValue
            | NSTextCheckingResult.CheckingType.address.rawValue
            | NSTextCheckingResult.CheckingType.date.rawValue
        var actions: [OCRAction] = []

        if let detector = try? NSDataDetector(types: types) {
            detector.enumerateMatches(in: text, range: fullRange) { result, _, _ in
                guard let result, let range = Range(result.range, in: text) else { return }
                let matched = String(text[range]).trimmingCharacters(in: .whitespacesAndNewlines)
                switch result.resultType {
                case .link:
                    guard let url = result.url else { return }
                    if url.scheme?.lowercased() == "mailto" {
                        let rawAddress = String(url.absoluteString.dropFirst("mailto:".count))
                        let address = rawAddress.removingPercentEncoding ?? matched
                        actions.append(OCRAction(kind: .composeEmail, payload: address, detail: address))
                    } else if ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                        actions.append(OCRAction(kind: .openLink, payload: url.absoluteString, detail: url.host ?? matched))
                    }
                case .phoneNumber:
                    actions.append(OCRAction(kind: .copyPhone, payload: result.phoneNumber ?? matched, detail: matched))
                case .address:
                    actions.append(OCRAction(kind: .openInMaps, payload: matched, detail: matched))
                case .date:
                    guard let date = result.date else { return }
                    actions.append(OCRAction(
                        kind: .addToCalendar,
                        payload: matched,
                        detail: date.formatted(date: .abbreviated, time: .shortened),
                        date: date,
                        duration: result.duration > 0 ? result.duration : 3_600
                    ))
                default:
                    break
                }
            }
        }

        if let csv = tableCSV(from: text) {
            actions.append(OCRAction(kind: .copyTableCSV, payload: csv, detail: "Detected table"))
        }
        if looksLikeCode(text) {
            actions.append(OCRAction(kind: .copyCode, payload: text, detail: "Detected code"))
        }

        var seen = Set<String>()
        return actions.filter {
            let fingerprint = "\($0.kind.rawValue)|\($0.payload.lowercased())"
            return seen.insert(fingerprint).inserted
        }
    }

    static func tableCSV(from text: String) -> String? {
        let lines = text.components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count >= 2 else { return nil }

        let separator: TableSeparator
        if lines.filter({ $0.contains("\t") }).count >= 2 { separator = .tab }
        else if lines.filter({ $0.filter { $0 == "|" }.count >= 1 }).count >= 2 { separator = .pipe }
        else if lines.filter({ $0.range(of: #"\s{2,}"#, options: .regularExpression) != nil }).count >= 2 {
            separator = .spaces
        } else { return nil }

        let rows = lines.compactMap { split($0, using: separator) }
        guard rows.count >= 2,
              let width = rows.map(\.count).max(),
              width >= 2,
              rows.filter({ $0.count == width }).count >= 2 else { return nil }
        return rows.map { row in
            row.map(csvEscape).joined(separator: ",")
        }.joined(separator: "\n")
    }

    static func looksLikeCode(_ text: String) -> Bool {
        let indicators = [
            "func ", "let ", "var ", "class ", "struct ", "import ",
            "const ", "function ", "=>", "</", "{", "}", ";", "#!/"
        ]
        let hits = indicators.reduce(0) { $0 + (text.contains($1) ? 1 : 0) }
        let indentedLines = text.components(separatedBy: .newlines)
            .filter { $0.hasPrefix("    ") || $0.hasPrefix("\t") }.count
        return text.count >= 24 && (hits >= 2 || (hits >= 1 && indentedLines >= 2))
    }

    private enum TableSeparator { case tab, pipe, spaces }

    private static func split(_ line: String, using separator: TableSeparator) -> [String]? {
        let fields: [String]
        switch separator {
        case .tab:
            fields = line.components(separatedBy: "\t")
        case .pipe:
            fields = line.split(separator: "|", omittingEmptySubsequences: true).map(String.init)
        case .spaces:
            guard let expression = try? NSRegularExpression(pattern: #"\s{2,}"#) else { return nil }
            let mutable = NSMutableString(string: line)
            expression.replaceMatches(
                in: mutable,
                range: NSRange(location: 0, length: mutable.length),
                withTemplate: "\t"
            )
            fields = (mutable as String).components(separatedBy: "\t")
        }
        let cleaned = fields.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        return cleaned.count >= 2 ? cleaned : nil
    }

    private static func csvEscape(_ value: String) -> String {
        guard value.contains(",") || value.contains("\"") || value.contains("\n") else { return value }
        return "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}

@MainActor
enum OCRActionHandler {
    static func perform(_ action: OCRAction) throws -> String {
        switch action.kind {
        case .openLink:
            guard let url = URL(string: action.payload), NSWorkspace.shared.open(url) else {
                throw CocoaError(.featureUnsupported)
            }
            return "Opened link"
        case .composeEmail:
            var components = URLComponents()
            components.scheme = "mailto"
            components.path = action.payload
            guard let url = components.url, NSWorkspace.shared.open(url) else {
                throw CocoaError(.featureUnsupported)
            }
            return "Opened new email"
        case .copyPhone:
            copy(action.payload)
            return "Phone number copied"
        case .openInMaps:
            var components = URLComponents(string: "https://maps.apple.com/")
            components?.queryItems = [URLQueryItem(name: "q", value: action.payload)]
            guard let url = components?.url, NSWorkspace.shared.open(url) else {
                throw CocoaError(.featureUnsupported)
            }
            return "Opened in Maps"
        case .addToCalendar:
            guard let start = action.date else { throw CocoaError(.fileReadCorruptFile) }
            let eventURL = try calendarEventURL(
                title: eventTitle(from: action.payload),
                start: start,
                duration: action.duration
            )
            guard NSWorkspace.shared.open(eventURL) else { throw CocoaError(.featureUnsupported) }
            return "Opened event in Calendar"
        case .copyTableCSV:
            copy(action.payload)
            return "CSV copied"
        case .copyCode:
            copy(action.payload)
            return "Code copied"
        }
    }

    private static func copy(_ value: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(value, forType: .string)
    }

    private static func eventTitle(from value: String) -> String {
        let compact = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return compact.isEmpty ? "Event from Screenshot" : "Event from Screenshot — \(compact)"
    }

    private static func calendarEventURL(title: String, start: Date, duration: TimeInterval) throws -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let end = start.addingTimeInterval(max(900, duration))
        let escapedTitle = title
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: "\n", with: "\\n")
        let ics = [
            "BEGIN:VCALENDAR",
            "VERSION:2.0",
            "PRODID:-//GrorPo//OCR Actions//EN",
            "BEGIN:VEVENT",
            "UID:\(UUID().uuidString)@grorpo.local",
            "DTSTAMP:\(formatter.string(from: .now))",
            "DTSTART:\(formatter.string(from: start))",
            "DTEND:\(formatter.string(from: end))",
            "SUMMARY:\(escapedTitle)",
            "END:VEVENT",
            "END:VCALENDAR",
        ].joined(separator: "\r\n") + "\r\n"
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrorPo-Calendar", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Screenshot Event-\(UUID().uuidString).ics")
        try Data(ics.utf8).write(to: url, options: .atomic)
        return url
    }
}
