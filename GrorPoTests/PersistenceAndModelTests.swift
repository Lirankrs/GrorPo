import CoreGraphics
import Foundation
@preconcurrency import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import GrorPo

final class PersistenceAndModelTests: XCTestCase {
    private var temporaryDirectory: URL!

    override func setUpWithError() throws {
        temporaryDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrorPoTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporaryDirectory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: temporaryDirectory)
    }

    func testShelfPersistenceRoundTripIncludesPinnedAndActions() async throws {
        let store = PersistenceStore(baseURL: temporaryDirectory)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let pinned = Shelf(
            createdAt: date,
            updatedAt: date,
            title: "Client Assets",
            position: ShelfPoint(x: 100, y: 200),
            isPinned: true,
            lastOpenedAt: date
        )
        let action = CustomAction(
            name: "Archive",
            actionType: .zip,
            parameters: [:],
            symbolName: "archivebox",
            enabled: true,
            appearsInInstantActions: false
        )
        try await store.save(ShelfArchive(pinned: [pinned], recent: [], customActions: [action]))
        let restored = try await store.load()
        XCTAssertEqual(restored.pinned.first?.title, "Client Assets")
        XCTAssertEqual(restored.pinned.first?.isPinned, true)
        XCTAssertEqual(restored.customActions, [action])
    }

    @MainActor
    func testRecentShelvesAreRestoredNewestFirst() async throws {
        let store = PersistenceStore(baseURL: temporaryDirectory)
        let old = Shelf(updatedAt: Date(timeIntervalSince1970: 10), title: "Old", position: ShelfPoint(x: 0, y: 0))
        let new = Shelf(updatedAt: Date(timeIntervalSince1970: 20), title: "New", position: ShelfPoint(x: 0, y: 0))
        try await store.save(ShelfArchive(recent: [old, new]))
        let suite = UserDefaults(suiteName: "GrorPoTests-\(UUID().uuidString)")!
        let manager = ShelfManager(persistence: store, transientStore: TransientStore(baseURL: temporaryDirectory), preferences: PreferencesStore(defaults: suite))
        await manager.start()
        XCTAssertEqual(manager.recentShelves.map(\.title), ["New", "Old"])
    }

    @MainActor
    func testParkedPinnedPocketRemainsClosedAfterRelaunch() async throws {
        let store = PersistenceStore(baseURL: temporaryDirectory)
        let parked = Shelf(
            title: "Upload Later",
            position: ShelfPoint(x: 0, y: 0),
            isPinned: true,
            isParked: true
        )
        try await store.save(ShelfArchive(pinned: [parked]))
        let suite = UserDefaults(suiteName: "GrorPoTests-\(UUID().uuidString)")!
        let manager = ShelfManager(
            persistence: store,
            transientStore: TransientStore(baseURL: temporaryDirectory),
            preferences: PreferencesStore(defaults: suite)
        )
        await manager.start()
        XCTAssertTrue(manager.shelves.isEmpty)
        XCTAssertEqual(manager.pinnedShelves.first?.isParked, true)
    }

    func testFileReferenceRestoresAndMissingFileIsReconciled() throws {
        let file = temporaryDirectory.appendingPathComponent("sample.txt")
        try Data("hello".utf8).write(to: file)
        let item = try FileReferenceService.makeItem(for: file)
        XCTAssertEqual(FileReferenceService.resolve(item).availability, .available)
        XCTAssertEqual(item.contentTypeIdentifier, UTType.plainText.identifier)
        try FileManager.default.removeItem(at: file)
        XCTAssertEqual(FileReferenceService.reconcile(item).availability, .missing)
    }

    @MainActor
    func testOutboundDragPayloadPublishesReadableFileURLs() throws {
        let source = temporaryDirectory.appendingPathComponent("Drag Me.txt")
        try Data("outbound drag".utf8).write(to: source)
        let item = try FileReferenceService.makeItem(for: source)
        let resolved = OutboundDragPayload.resolvedURLs(from: [item])
        XCTAssertEqual(resolved, [source.standardizedFileURL])

        let pasteboardItem = OutboundDragPayload.pasteboardItem(for: source)
        let exportedValue = try XCTUnwrap(pasteboardItem.string(forType: .fileURL))
        XCTAssertEqual(URL(string: exportedValue), source)
    }

    @MainActor
    func testFileDragSurfaceCannotMoveThePocketWindow() {
        let suite = UserDefaults(suiteName: "GrorPoTests-\(UUID().uuidString)")!
        let manager = ShelfManager(
            persistence: PersistenceStore(baseURL: temporaryDirectory),
            transientStore: TransientStore(baseURL: temporaryDirectory),
            preferences: PreferencesStore(defaults: suite)
        )
        let dragSurface = ShelfDragSourceView(shelfID: UUID(), items: [], manager: manager)

        XCTAssertFalse(dragSurface.mouseDownCanMoveWindow)
        XCTAssertTrue(ShelfWindowDragHandleView().mouseDownCanMoveWindow)
    }

    func testMultipleSelectedItemsCanBeRemovedFromPocketTogether() {
        let items = (1...5).map {
            ShelfItem(kind: .localFile, displayName: "File \($0).txt")
        }
        let result = ShelfItemRemoval.split(items, removing: Set(items.prefix(3).map(\.id)))

        XCTAssertEqual(result.removed.map(\.id), items.prefix(3).map(\.id))
        XCTAssertEqual(result.kept.map(\.id), items.suffix(2).map(\.id))
    }

    func testFilenameCollisionProducesSafeSuffix() throws {
        let original = temporaryDirectory.appendingPathComponent("Export.png")
        try Data().write(to: original)
        let candidate = FilenameUtilities.uniqueURL(in: temporaryDirectory, desiredName: "Export.png")
        XCTAssertEqual(candidate.lastPathComponent, "Export 2.png")
    }

    @MainActor
    func testRenameNeverOverwritesAnExistingFile() async throws {
        let source = temporaryDirectory.appendingPathComponent("Draft.txt")
        let existing = temporaryDirectory.appendingPathComponent("Final.txt")
        try Data("draft".utf8).write(to: source)
        try Data("existing".utf8).write(to: existing)
        let item = try FileReferenceService.makeItem(for: source)

        let renamed = try await FileActionService().rename(item, to: "Final.txt")
        XCTAssertEqual(renamed.lastPathComponent, "Final 2.txt")
        XCTAssertEqual(try String(contentsOf: existing, encoding: .utf8), "existing")
        XCTAssertEqual(try String(contentsOf: renamed, encoding: .utf8), "draft")
    }

    @MainActor
    func testZipCanBeWrittenToTheChosenDestination() async throws {
        let source = temporaryDirectory.appendingPathComponent("Client Notes.txt")
        try Data("hello from GrorPo".utf8).write(to: source)
        let item = try FileReferenceService.makeItem(for: source)
        let chosenDestination = temporaryDirectory.appendingPathComponent("Delivery.zip")

        let output = try await FileActionService().createZip(
            from: [item],
            to: chosenDestination
        )

        XCTAssertEqual(output, chosenDestination)
        XCTAssertTrue(FileManager.default.fileExists(atPath: chosenDestination.path))
        XCTAssertGreaterThan(
            try Data(contentsOf: chosenDestination).count,
            0
        )
    }

    func testCustomActionSerialization() throws {
        let action = CustomAction(
            name: "Resize to 1920",
            actionType: .resizeImage,
            parameters: ["maximumPixelSize": "1920"],
            symbolName: "arrow.down.right.and.arrow.up.left",
            enabled: true,
            appearsInInstantActions: true
        )
        let data = try JSONEncoder().encode(action)
        XCTAssertEqual(try JSONDecoder().decode(CustomAction.self, from: data), action)
    }

    func testFolderRulesEvaluateAndOrAndMetadata() throws {
        let png = temporaryDirectory.appendingPathComponent("screenshot.png")
        try Data(repeating: 1, count: 512).write(to: png)
        let extensionRule = FolderRule(field: .fileExtension, comparison: .equals, value: "png")
        let nameRule = FolderRule(field: .filename, comparison: .contains, value: "screen")
        let pdfRule = FolderRule(field: .fileExtension, comparison: .equals, value: "pdf")
        XCTAssertTrue(FolderRuleEvaluator.matches(url: png, rules: [extensionRule, nameRule], using: .and))
        XCTAssertTrue(FolderRuleEvaluator.matches(url: png, rules: [pdfRule, nameRule], using: .or))
        XCTAssertFalse(FolderRuleEvaluator.matches(url: png, rules: [pdfRule, nameRule], using: .and))
    }

    func testProtectedPNGContainsPermanentBlackRedaction() async throws {
        let sourceURL = temporaryDirectory.appendingPathComponent("Source.png")
        let outputURL = temporaryDirectory.appendingPathComponent("Protected.png")
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: nil,
            width: 100,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 100, height: 100))
        let sourceImage = try XCTUnwrap(context.makeImage())
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(
            sourceURL as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        ))
        CGImageDestinationAddImage(destination, sourceImage, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        _ = try await PrivacyShieldImageRedactor.writeProtectedPNG(
            sourceURL: sourceURL,
            normalizedRegions: [CGRect(x: 0.4, y: 0.4, width: 0.2, height: 0.2)],
            destinationURL: outputURL
        )

        let protectedSource = try XCTUnwrap(CGImageSourceCreateWithURL(outputURL as CFURL, nil))
        let protectedImage = try XCTUnwrap(CGImageSourceCreateImageAtIndex(protectedSource, 0, nil))
        let data = try XCTUnwrap(protectedImage.dataProvider?.data) as Data
        let center = 50 * protectedImage.bytesPerRow + 50 * 4
        let corner = 5 * protectedImage.bytesPerRow + 5 * 4
        XCTAssertLessThan(data[center], 10)
        XCTAssertGreaterThan(data[corner], 240)
    }
}
