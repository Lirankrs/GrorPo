import Foundation
import UniformTypeIdentifiers

enum FolderRuleEvaluator {
    static func matches(url: URL, rules: [FolderRule], using operation: FolderRuleOperator) -> Bool {
        guard !rules.isEmpty else { return true }
        let results = rules.map { matches(url: url, rule: $0) }
        return operation == .and ? results.allSatisfy { $0 } : results.contains(true)
    }

    static func matches(url: URL, rule: FolderRule) -> Bool {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey, .fileSizeKey])
        let candidate: String
        switch rule.field {
        case .filename: candidate = url.lastPathComponent
        case .fileExtension: candidate = url.pathExtension
        case .contentType: candidate = values?.contentType?.identifier ?? ""
        case .isDirectory: candidate = (values?.isDirectory == true).description
        case .size: candidate = String(values?.fileSize ?? 0)
        }

        switch rule.comparison {
        case .equals:
            return candidate.localizedCaseInsensitiveCompare(rule.value) == .orderedSame
        case .contains:
            return candidate.localizedCaseInsensitiveContains(rule.value)
        case .hasSuffix:
            return candidate.lowercased().hasSuffix(rule.value.lowercased())
        case .greaterThan:
            return (Double(candidate) ?? 0) > (Double(rule.value) ?? .infinity)
        case .lessThan:
            return (Double(candidate) ?? 0) < (Double(rule.value) ?? -.infinity)
        }
    }
}
