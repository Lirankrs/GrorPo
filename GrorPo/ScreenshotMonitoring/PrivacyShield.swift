import AppKit
import Foundation
@preconcurrency import ImageIO
import UniformTypeIdentifiers

enum SensitiveDataKind: String, CaseIterable, Sendable {
    case secret
    case creditCard
    case iban
    case email
    case phone
    case identityNumber
    case address

    var title: String {
        switch self {
        case .secret: "Secret or API key"
        case .creditCard: "Payment card"
        case .iban: "Bank account"
        case .email: "Email address"
        case .phone: "Phone number"
        case .identityNumber: "ID number"
        case .address: "Street address"
        }
    }

    var symbol: String {
        switch self {
        case .secret: "key.fill"
        case .creditCard: "creditcard.fill"
        case .iban: "building.columns.fill"
        case .email: "envelope.fill"
        case .phone: "phone.fill"
        case .identityNumber: "person.text.rectangle.fill"
        case .address: "mappin.and.ellipse"
        }
    }

    var replacement: String { "[REDACTED \(title.uppercased())]" }
}

struct TextSpan: Hashable, Sendable {
    let location: Int
    let length: Int

    var nsRange: NSRange { NSRange(location: location, length: length) }
    var upperBound: Int { location + length }

    func intersects(_ other: TextSpan) -> Bool {
        location < other.upperBound && other.location < upperBound
    }
}

struct SensitiveFinding: Identifiable, Hashable, Sendable {
    let kind: SensitiveDataKind
    let span: TextSpan
    let value: String

    var id: String { "\(kind.rawValue)-\(span.location)-\(span.length)" }
}

enum PrivacyShield {
    static func findings(in text: String, includeAddresses: Bool = false) -> [SensitiveFinding] {
        guard !text.isEmpty else { return [] }
        let fullRange = NSRange(text.startIndex..<text.endIndex, in: text)
        var candidates: [SensitiveFinding] = []

        appendMatches(
            pattern: #"(?i)\b(?:AKIA[0-9A-Z]{16}|AIza[0-9A-Za-z_-]{35}|sk-[A-Za-z0-9_-]{16,}|gh[pousr]_[A-Za-z0-9]{20,}|xox[baprs]-[A-Za-z0-9-]{10,}|[A-Za-z0-9_-]{15,}\.[A-Za-z0-9_-]{10,}\.[A-Za-z0-9_-]{10,})\b"#,
            kind: .secret,
            text: text,
            range: fullRange,
            into: &candidates
        )
        appendMatches(
            pattern: #"(?i)\b(?:api[_ -]?key|client[_ -]?secret|access[_ -]?token|auth[_ -]?token|password|passwd)\s*[:=]\s*[\"']?[^\s\"']{6,}"#,
            kind: .secret,
            text: text,
            range: fullRange,
            into: &candidates
        )
        appendMatches(
            pattern: #"\b[A-Z]{2}[0-9]{2}(?:[ ]?[A-Z0-9]){11,30}\b"#,
            kind: .iban,
            text: text,
            range: fullRange,
            validator: { isValidIBAN($0) },
            into: &candidates
        )
        appendMatches(
            pattern: #"(?<!\d)(?:\d[ -]?){12,18}\d(?!\d)"#,
            kind: .creditCard,
            text: text,
            range: fullRange,
            validator: { value in
                let digits = value.filter(\.isNumber)
                return (13...19).contains(digits.count) && passesLuhn(digits)
            },
            into: &candidates
        )
        appendMatches(
            pattern: #"(?<!\d)\d{9}(?!\d)"#,
            kind: .identityNumber,
            text: text,
            range: fullRange,
            validator: { isValidIsraeliID($0) },
            into: &candidates
        )
        appendMatches(
            pattern: #"(?i)\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b"#,
            kind: .email,
            text: text,
            range: fullRange,
            into: &candidates
        )

        let detectorTypes = NSTextCheckingResult.CheckingType.phoneNumber.rawValue
            | (includeAddresses ? NSTextCheckingResult.CheckingType.address.rawValue : 0)
        if let detector = try? NSDataDetector(types: detectorTypes) {
            detector.enumerateMatches(in: text, range: fullRange) { result, _, _ in
                guard let result, result.range.length > 0,
                      let swiftRange = Range(result.range, in: text) else { return }
                let kind: SensitiveDataKind = result.resultType == .address ? .address : .phone
                let value = String(text[swiftRange])
                guard kind != .phone || value.filter(\.isNumber).count >= 7 else { return }
                candidates.append(SensitiveFinding(
                    kind: kind,
                    span: TextSpan(location: result.range.location, length: result.range.length),
                    value: value
                ))
            }
        }

        return removeOverlaps(from: candidates)
    }

    static func protectedText(_ text: String, includeAddresses: Bool = false) -> String {
        protectedText(text, findings: findings(in: text, includeAddresses: includeAddresses))
    }

    static func protectedText(_ text: String, findings: [SensitiveFinding]) -> String {
        let result = NSMutableString(string: text)
        for finding in findings.sorted(by: { $0.span.location > $1.span.location }) {
            guard finding.span.location >= 0,
                  finding.span.upperBound <= result.length else { continue }
            result.replaceCharacters(in: finding.span.nsRange, with: finding.kind.replacement)
        }
        return result as String
    }

    static func summary(_ findings: [SensitiveFinding]) -> String {
        guard !findings.isEmpty else { return "No sensitive data detected" }
        let grouped = Dictionary(grouping: findings, by: \.kind)
        return grouped
            .sorted { $0.key.title < $1.key.title }
            .map { kind, values in "\(values.count) \(kind.title.lowercased())\(values.count == 1 ? "" : "s")" }
            .joined(separator: ", ")
    }

    private static func appendMatches(
        pattern: String,
        kind: SensitiveDataKind,
        text: String,
        range: NSRange,
        validator: (String) -> Bool = { _ in true },
        into output: inout [SensitiveFinding]
    ) {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return }
        for match in expression.matches(in: text, range: range) {
            guard let swiftRange = Range(match.range, in: text) else { continue }
            let value = String(text[swiftRange])
            guard validator(value) else { continue }
            output.append(SensitiveFinding(
                kind: kind,
                span: TextSpan(location: match.range.location, length: match.range.length),
                value: value
            ))
        }
    }

    private static func removeOverlaps(from findings: [SensitiveFinding]) -> [SensitiveFinding] {
        let priority: [SensitiveDataKind: Int] = [
            .secret: 0, .creditCard: 1, .iban: 2, .identityNumber: 3,
            .email: 4, .phone: 5, .address: 6
        ]
        let sorted = findings.sorted {
            if $0.span.location != $1.span.location { return $0.span.location < $1.span.location }
            if $0.span.length != $1.span.length { return $0.span.length > $1.span.length }
            return priority[$0.kind, default: 99] < priority[$1.kind, default: 99]
        }
        var accepted: [SensitiveFinding] = []
        for finding in sorted where !accepted.contains(where: { $0.span.intersects(finding.span) }) {
            accepted.append(finding)
        }
        return accepted
    }

    private static func passesLuhn(_ digits: String) -> Bool {
        let values = digits.compactMap(\.wholeNumberValue)
        guard values.count == digits.count else { return false }
        let sum = values.reversed().enumerated().reduce(0) { partial, pair in
            let (offset, digit) = pair
            guard offset.isMultiple(of: 2) == false else { return partial + digit }
            let doubled = digit * 2
            return partial + (doubled > 9 ? doubled - 9 : doubled)
        }
        return sum.isMultiple(of: 10)
    }

    private static func isValidIsraeliID(_ value: String) -> Bool {
        let digits = value.compactMap(\.wholeNumberValue)
        guard digits.count == 9 else { return false }
        let sum = digits.enumerated().reduce(0) { partial, pair in
            let product = pair.element * (pair.offset.isMultiple(of: 2) ? 1 : 2)
            return partial + (product > 9 ? product - 9 : product)
        }
        return sum.isMultiple(of: 10)
    }

    private static func isValidIBAN(_ value: String) -> Bool {
        let compact = value.filter { !$0.isWhitespace }.uppercased()
        guard (15...34).contains(compact.count),
              compact.prefix(2).allSatisfy(\.isLetter),
              compact.dropFirst(2).prefix(2).allSatisfy(\.isNumber) else { return false }
        let rearranged = compact.dropFirst(4) + compact.prefix(4)
        var remainder = 0
        for character in rearranged {
            let part: String
            if let digit = character.wholeNumberValue { part = String(digit) }
            else if let ascii = character.asciiValue { part = String(Int(ascii) - 55) }
            else { return false }
            for digit in part.compactMap(\.wholeNumberValue) {
                remainder = (remainder * 10 + digit) % 97
            }
        }
        return remainder == 1
    }
}

enum PrivacyShieldImageRedactor {
    static func writeProtectedPNG(
        sourceURL: URL,
        normalizedRegions: [CGRect],
        destinationURL: URL
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
                  let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
                  let colorSpace = image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                    data: nil,
                    width: image.width,
                    height: image.height,
                    bitsPerComponent: 8,
                    bytesPerRow: 0,
                    space: colorSpace,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                throw CocoaError(.fileReadCorruptFile)
            }

            let canvas = CGRect(x: 0, y: 0, width: image.width, height: image.height)
            context.draw(image, in: canvas)
            context.setFillColor(NSColor.black.cgColor)
            for normalized in normalizedRegions {
                var region = CGRect(
                    x: normalized.minX * canvas.width,
                    y: normalized.minY * canvas.height,
                    width: normalized.width * canvas.width,
                    height: normalized.height * canvas.height
                )
                let padding = max(4, canvas.width * 0.004)
                region = region.insetBy(dx: -padding, dy: -padding).intersection(canvas)
                context.fill(region)
            }

            guard let outputImage = context.makeImage(),
                  let destination = CGImageDestinationCreateWithURL(
                    destinationURL as CFURL,
                    UTType.png.identifier as CFString,
                    1,
                    nil
                  ) else {
                throw CocoaError(.fileWriteUnknown)
            }
            CGImageDestinationAddImage(destination, outputImage, nil)
            guard CGImageDestinationFinalize(destination) else {
                throw CocoaError(.fileWriteUnknown)
            }
            return destinationURL
        }.value
    }
}
