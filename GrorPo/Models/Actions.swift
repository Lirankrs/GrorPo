import Foundation

enum CustomActionType: String, Codable, CaseIterable, Sendable {
    case zip, copyTo, moveTo, resizeImage, convertImage, script
}

struct CustomAction: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var actionType: CustomActionType
    var parameters: [String: String]
    var symbolName: String
    var enabled: Bool
    var appearsInInstantActions: Bool
}

enum FolderRuleOperator: String, Codable, Sendable { case and, or }
enum FolderRuleField: String, Codable, Sendable { case filename, fileExtension, contentType, isDirectory, size }
enum FolderRuleComparison: String, Codable, Sendable { case equals, contains, hasSuffix, greaterThan, lessThan }

struct FolderRule: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var field: FolderRuleField
    var comparison: FolderRuleComparison
    var value: String
}

struct FolderMonitorConfiguration: Identifiable, Codable, Equatable, Sendable {
    var id = UUID()
    var name: String
    var folderURL: URL
    var bookmarkData: Data?
    var enabled = true
    var appendToLatestShelf = false
    var ruleOperator: FolderRuleOperator = .or
    var rules: [FolderRule] = []
}
