import CoreGraphics
import Foundation
import UniformTypeIdentifiers
import XCTest

@testable import GrorPo

final class OrbitAndAutomationTests: XCTestCase {
  func testOrbitGeometrySelectsEachVisualBranch() {
    let bounds = CGRect(x: 0, y: 0, width: 310, height: 278)
    XCTAssertEqual(OrbitGeometry.intent(at: CGPoint(x: 155, y: 228), in: bounds), .transform)
    XCTAssertEqual(OrbitGeometry.intent(at: CGPoint(x: 65, y: 54), in: bounds), .keep)
    XCTAssertEqual(OrbitGeometry.intent(at: CGPoint(x: 245, y: 54), in: bounds), .route)
    XCTAssertEqual(OrbitGeometry.intent(at: .zero, in: .zero), .keep)
  }

  func testSmartRoutingUsesContentAndSourceContext() {
    let item = ShelfItem(
      kind: .image,
      contentTypeIdentifier: UTType.png.identifier,
      displayName: "Artwork.png"
    )
    let generic = DestinationProfile(
      title: "Generic", folderURL: URL(fileURLWithPath: "/tmp/generic"))
    let contextual = DestinationProfile(
      title: "Design Exports",
      folderURL: URL(fileURLWithPath: "/tmp/design"),
      contentTypeIdentifiers: [UTType.png.identifier],
      sourceBundleIdentifiers: ["com.apple.Preview"]
    )

    let result = SmartRoutingService.best(
      destinations: [generic, contextual],
      items: [item],
      sourceBundleIdentifier: "com.apple.Preview",
      now: Date(timeIntervalSince1970: 100)
    )
    XCTAssertEqual(result?.title, "Design Exports")
  }

  func testSmartRoutingHonorsFavoriteDestinations() {
    var favorite = DestinationProfile(
      title: "Favorite", folderURL: URL(fileURLWithPath: "/tmp/favorite"))
    favorite.isFavorite = true
    var frequent = DestinationProfile(
      title: "Frequent", folderURL: URL(fileURLWithPath: "/tmp/frequent"))
    frequent.usageCount = 3
    XCTAssertEqual(
      SmartRoutingService.best(
        destinations: [frequent, favorite], items: [], sourceBundleIdentifier: nil)?.id,
      favorite.id
    )
  }

  func testSuggestionAppearsAfterThreeMatchingRoutes() {
    let destination = URL(fileURLWithPath: "/tmp/Client Delivery", isDirectory: true)
    let history = (0..<3).map { offset in
      DragHistoryEntry(
        createdAt: Date(timeIntervalSince1970: Double(offset)),
        operation: .copy,
        title: "Routed",
        sourceURLs: [],
        outputURLs: [destination.appendingPathComponent("file-\(offset).png")],
        destinationURL: destination,
        itemIDs: [],
        contentTypeIdentifiers: [UTType.png.identifier],
        sourceBundleIdentifier: "com.apple.Preview"
      )
    }

    let suggestions = WorkflowSuggestionEngine.suggestions(from: history, existingFingerprints: [])
    XCTAssertEqual(suggestions.count, 1)
    XCTAssertEqual(suggestions[0].proposedRecipe.steps.first?.kind, .copyTo)
    XCTAssertEqual(
      suggestions[0].proposedRecipe.steps.first?.parameters["destinationPath"], destination.path)
    XCTAssertTrue(
      WorkflowSuggestionEngine.suggestions(
        from: history,
        existingFingerprints: [suggestions[0].fingerprint]
      ).isEmpty
    )
  }

  func testHistoryUndoabilityMatchesOperationSafety() {
    let itemID = UUID()
    let collected = DragHistoryEntry(
      operation: .collect,
      title: "Kept",
      sourceURLs: [],
      outputURLs: [],
      itemIDs: [itemID],
      contentTypeIdentifiers: []
    )
    let copied = DragHistoryEntry(
      operation: .copy,
      title: "Copied",
      sourceURLs: [],
      outputURLs: [URL(fileURLWithPath: "/tmp/output")],
      itemIDs: [],
      contentTypeIdentifiers: []
    )
    let moved = DragHistoryEntry(
      operation: .move,
      title: "Moved",
      sourceURLs: [],
      outputURLs: [URL(fileURLWithPath: "/tmp/output")],
      itemIDs: [],
      contentTypeIdentifiers: []
    )
    XCTAssertTrue(collected.isUndoable)
    XCTAssertTrue(copied.isUndoable)
    XCTAssertFalse(moved.isUndoable, "A move cannot be undone by trashing its output")
  }

  func testLegacyShelfDecodingSuppliesNewProductivityDefaults() throws {
    let shelf = Shelf(title: "Legacy", position: ShelfPoint(x: 12, y: 34))
    let encoded = try JSONEncoder().encode(shelf)
    var object = try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
    ["purpose", "tags", "isPrivate", "isParked", "expiresAt", "sourceBundleIdentifier"].forEach {
      object.removeValue(forKey: $0)
    }
    let legacyData = try JSONSerialization.data(withJSONObject: object)
    let decoded = try JSONDecoder().decode(Shelf.self, from: legacyData)
    XCTAssertEqual(decoded.title, "Legacy")
    XCTAssertEqual(decoded.tags, [])
    XCTAssertFalse(decoded.isPrivate)
    XCTAssertFalse(decoded.isParked)
    XCTAssertNil(decoded.expiresAt)
  }

  func testVersionOneArchiveAndPreferencesRemainCompatible() throws {
    let archive = try JSONDecoder().decode(ShelfArchive.self, from: Data(#"{"version":1}"#.utf8))
    XCTAssertEqual(archive.version, 1)
    XCTAssertTrue(archive.history.isEmpty)
    XCTAssertTrue(archive.destinations.isEmpty)
    XCTAssertTrue(archive.recipes.isEmpty)

    let preferences = try JSONDecoder().decode(AppPreferences.self, from: Data("{}".utf8))
    XCTAssertFalse(preferences.orbitEnabled)
    XCTAssertTrue(preferences.smartRoutingEnabled)
    XCTAssertTrue(preferences.screenshotTextNoteEnabled)
    XCTAssertTrue(preferences.privacyShieldEnabled)
    XCTAssertTrue(preferences.ocrActionsEnabled)
    XCTAssertTrue(preferences.secureWorkStopsOnUnlock)
    XCTAssertEqual(preferences.historyLimit, 80)
  }

  func testScreenshotTextRecognitionAcceptsHebrewAndLatinText() {
    XCTAssertTrue(ScreenshotTextRecognition.isMeaningful("שלום עולם"))
    XCTAssertTrue(ScreenshotTextRecognition.isMeaningful("Invoice 42"))
  }

  func testScreenshotTextRecognitionRejectsVisualNoise() {
    XCTAssertFalse(ScreenshotTextRecognition.isMeaningful("  • — … !!  "))
    XCTAssertFalse(ScreenshotTextRecognition.isMeaningful("A1"))
  }

  func testScreenshotTextNormalizationTrimsAndCollapsesBlankLines() {
    let source = "  First line  \r\n\r\n  \r\n Second line \r\n"
    XCTAssertEqual(ScreenshotTextRecognition.normalized(source), "First line\n\nSecond line")
  }

  func testScreenshotNoteTitleUsesAndLimitsFirstLine() {
    XCTAssertEqual(ScreenshotTextRecognition.noteTitle(from: "Receipt total\n₪42"), "Receipt total")
    XCTAssertLessThanOrEqual(ScreenshotTextRecognition.noteTitle(from: String(repeating: "x", count: 80)).count, 48)
  }

  func testPrivacyShieldRedactsSecretsCardsAndContactDetails() {
    let source = """
    API key: example_api_key_for_unit_test_123
    Card: 4111 1111 1111 1111
    Email: dev@example.com
    Phone: +972 50-123-4567
    """
    let findings = PrivacyShield.findings(in: source)
    let kinds = Set(findings.map(\.kind))
    XCTAssertTrue(kinds.contains(.secret))
    XCTAssertTrue(kinds.contains(.creditCard))
    XCTAssertTrue(kinds.contains(.email))
    XCTAssertTrue(kinds.contains(.phone))

    let protected = PrivacyShield.protectedText(source, findings: findings)
    XCTAssertFalse(protected.contains("example_api_key_for_unit_test_123"))
    XCTAssertFalse(protected.contains("4111 1111 1111 1111"))
    XCTAssertFalse(protected.contains("dev@example.com"))
    XCTAssertTrue(protected.contains("[REDACTED"))
  }

  func testPrivacyShieldValidatesStructuredNumbersBeforeRedacting() {
    let findings = PrivacyShield.findings(in: "Invalid card 4111 1111 1111 1112 and ID 123456782")
    XCTAssertFalse(findings.contains { $0.kind == .creditCard })
    XCTAssertTrue(findings.contains { $0.kind == .identityNumber })
  }

  func testPrivacyShieldAddressDetectionIsOptIn() {
    let source = "Meet at 1 Infinite Loop, Cupertino, CA 95014"
    XCTAssertFalse(PrivacyShield.findings(in: source).contains { $0.kind == .address })
    XCTAssertTrue(PrivacyShield.findings(in: source, includeAddresses: true).contains { $0.kind == .address })
  }

  func testOCRActionsRecognizeLinksAndContext() {
    let actions = OCRActionDetector.actions(in: "Visit https://example.com or call +1 415 555 2671")
    XCTAssertTrue(actions.contains { $0.kind == .openLink })
    XCTAssertTrue(actions.contains { $0.kind == .copyPhone })
  }

  func testOCRActionsConvertDetectedTablesToCSV() {
    let source = "Name | Role\nDana | Design\nAri | Engineering"
    XCTAssertEqual(
      OCRActionDetector.tableCSV(from: source),
      "Name,Role\nDana,Design\nAri,Engineering"
    )
    XCTAssertTrue(OCRActionDetector.actions(in: source).contains { $0.kind == .copyTableCSV })
  }

  func testOCRActionsRecognizeCodeWithoutFlaggingNormalNotes() {
    XCTAssertTrue(OCRActionDetector.looksLikeCode("import SwiftUI\nstruct Demo {\n    let value = 1\n}"))
    XCTAssertFalse(OCRActionDetector.looksLikeCode("Remember to buy coffee after the meeting."))
  }

  func testRecipesAndCollectionsSerialize() throws {
    let recipe = WorkflowRecipe(
      name: "Delivery",
      detail: "Copy to delivery",
      symbolName: "arrow.triangle.branch",
      steps: [WorkflowStep(kind: .copyTo, parameters: ["destinationPath": "/tmp/Delivery"])]
    )
    XCTAssertEqual(
      try JSONDecoder().decode(WorkflowRecipe.self, from: JSONEncoder().encode(recipe)), recipe)

    let collections = SmartCollection.builtIns
    XCTAssertEqual(Set(collections.map(\.source)), Set([.downloads, .screenshots]))
    XCTAssertTrue(collections.allSatisfy { !$0.enabled })
  }
}
