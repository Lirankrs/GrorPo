import Foundation

enum OrbitIntent: String, Codable, CaseIterable, Identifiable, Sendable {
  case keep
  case transform
  case route

  var id: String { rawValue }

  var title: String {
    switch self {
    case .keep: "Keep"
    case .transform: "Transform"
    case .route: "Route"
    }
  }

  var symbolName: String {
    switch self {
    case .keep: "shippingbox.fill"
    case .transform: "wand.and.stars"
    case .route: "arrow.triangle.branch"
    }
  }
}

struct OrbitDropPreview: Equatable, Sendable {
  var itemCount: Int
  var containsImages: Bool
  var containsFolders: Bool
  var containsText: Bool
  var displayNames: [String]
  var sourceURLs: [URL]
  var contentTypeIdentifiers: [String]

  static let empty = OrbitDropPreview(
    itemCount: 0,
    containsImages: false,
    containsFolders: false,
    containsText: false,
    displayNames: [],
    sourceURLs: [],
    contentTypeIdentifiers: []
  )

  var itemDescription: String {
    if itemCount == 1 { return displayNames.first ?? "1 item" }
    return "\(itemCount) items"
  }
}

enum DragHistoryOperation: String, Codable, Sendable {
  case collect
  case copy
  case move
  case transform
  case recipe
  case park
}

struct DragHistoryEntry: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var createdAt = Date.now
  var operation: DragHistoryOperation
  var title: String
  var sourceURLs: [URL]
  var outputURLs: [URL]
  var destinationURL: URL?
  var shelfID: UUID?
  var itemIDs: [UUID]
  var contentTypeIdentifiers: [String]
  var sourceBundleIdentifier: String?
  var undoneAt: Date?

  var isUndoable: Bool {
    guard undoneAt == nil else { return false }
    if operation == .collect { return !itemIDs.isEmpty }
    return !outputURLs.isEmpty
      && (operation == .copy || operation == .transform || operation == .recipe)
  }
}

struct DestinationProfile: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var title: String
  var folderURL: URL
  var bookmarkData: Data?
  var usageCount = 0
  var lastUsedAt: Date?
  var contentTypeIdentifiers: [String] = []
  var sourceBundleIdentifiers: [String] = []
  var isFavorite = false

  var resolvedURL: URL {
    guard let bookmarkData else { return folderURL }
    var stale = false
    return
      (try? URL(
        resolvingBookmarkData: bookmarkData,
        options: [.withSecurityScope, .withoutUI],
        relativeTo: nil,
        bookmarkDataIsStale: &stale
      )) ?? folderURL
  }
}

enum WorkflowStepKind: String, Codable, CaseIterable, Sendable {
  case resizeImages
  case convertImages
  case renameCopies
  case createZip
  case copyTo
  case moveTo
  case extractText
}

struct WorkflowStep: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var kind: WorkflowStepKind
  var parameters: [String: String] = [:]
}

struct WorkflowRecipe: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var name: String
  var detail: String
  var symbolName: String
  var steps: [WorkflowStep]
  var enabled = true
  var isBuiltIn = false
  var runCount = 0
  var lastRunAt: Date?

  static let builtIns: [WorkflowRecipe] = [
    WorkflowRecipe(
      name: "Share-ready Images",
      detail: "Resize images to 1920 px, then create a ZIP",
      symbolName: "photo.stack",
      steps: [
        WorkflowStep(kind: .resizeImages, parameters: ["maximumPixelSize": "1920"]),
        WorkflowStep(kind: .createZip),
      ],
      isBuiltIn: true
    ),
    WorkflowRecipe(
      name: "Archive Bundle",
      detail: "Create a collision-safe ZIP beside the first item",
      symbolName: "archivebox.fill",
      steps: [WorkflowStep(kind: .createZip)],
      isBuiltIn: true
    ),
    WorkflowRecipe(
      name: "Extract Image Text",
      detail: "Recognize text on-device and copy it to the clipboard",
      symbolName: "text.viewfinder",
      steps: [WorkflowStep(kind: .extractText)],
      isBuiltIn: true
    ),
  ]
}

enum AutomationSuggestionState: String, Codable, Sendable {
  case pending
  case accepted
  case dismissed
}

struct AutomationSuggestion: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var createdAt = Date.now
  var title: String
  var reason: String
  var fingerprint: String
  var proposedRecipe: WorkflowRecipe
  var state: AutomationSuggestionState = .pending
}

enum SmartCollectionSource: String, Codable, CaseIterable, Sendable {
  case downloads
  case screenshots
  case customFolder
}

struct SmartCollection: Identifiable, Codable, Equatable, Sendable {
  var id = UUID()
  var name: String
  var source: SmartCollectionSource
  var folderURL: URL?
  var bookmarkData: Data?
  var enabled = false
  var appendToLatestPocket = true
  var privacyMode = false
  var autoExpireMinutes = 0
  var rules: [FolderRule] = []

  static var builtIns: [SmartCollection] {
    [
      SmartCollection(
        name: "Recent Downloads",
        source: .downloads,
        rules: []
      ),
      SmartCollection(
        name: "Screenshots",
        source: .screenshots,
        rules: [
          FolderRule(field: .fileExtension, comparison: .equals, value: "png"),
          FolderRule(field: .fileExtension, comparison: .equals, value: "jpg"),
          FolderRule(field: .fileExtension, comparison: .equals, value: "heic"),
        ]
      ),
    ]
  }
}

struct OperationReceipt: Identifiable, Equatable, Sendable {
  enum Tone: Equatable, Sendable { case success, warning, failure }

  var id = UUID()
  var title: String
  var detail: String
  var tone: Tone
  var historyEntryID: UUID?
}
