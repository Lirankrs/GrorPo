import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

enum ShelfItemRemoval {
    static func split(_ items: [ShelfItem], removing itemIDs: Set<UUID>) -> (kept: [ShelfItem], removed: [ShelfItem]) {
        (
            kept: items.filter { !itemIDs.contains($0.id) },
            removed: items.filter { itemIDs.contains($0.id) }
        )
    }
}

@MainActor
final class ShelfManager: ObservableObject {
    @Published private(set) var shelves: [Shelf] = []
    @Published private(set) var pinnedShelves: [Shelf] = []
    @Published private(set) var recentShelves: [Shelf] = []
    @Published private(set) var dropTargetedShelfIDs: Set<UUID> = []
    @Published var activeShelfID: UUID?
    @Published private(set) var orbitShelfIDs: Set<UUID> = []
    @Published private(set) var orbitIntents: [UUID: OrbitIntent] = [:]
    @Published private(set) var orbitPreviews: [UUID: OrbitDropPreview] = [:]
    @Published private(set) var operationReceipts: [UUID: OperationReceipt] = [:]
    @Published private(set) var history: [DragHistoryEntry] = []
    @Published private(set) var destinations: [DestinationProfile] = []
    @Published private(set) var recipes: [WorkflowRecipe] = []
    @Published private(set) var suggestions: [AutomationSuggestion] = []
    @Published private(set) var smartCollections: [SmartCollection] = []

    let quickLook = QuickLookCoordinator()
    let fileActions: FileActionService
    let workflowEngine: WorkflowEngine
    let transientStore: TransientStore
    let preferences: PreferencesStore

    private let persistence: PersistenceStore
    private var panelControllers: [UUID: ShelfPanelController] = [:]
    @Published private(set) var customActions: [CustomAction] = []
    @Published private(set) var folderMonitorConfigurations: [FolderMonitorConfiguration] = []
    let scriptRunner = ScriptRunner()
    private var expirationTimer: Timer?
    private var libraryController: OrbitLibraryWindowController?
    private var screenshotTextNoteControllers: [UUID: ScreenshotTextNoteWindowController] = [:]

    init(persistence: PersistenceStore, transientStore: TransientStore, preferences: PreferencesStore) {
        self.persistence = persistence
        self.transientStore = transientStore
        self.preferences = preferences
        let fileActions = FileActionService()
        self.fileActions = fileActions
        workflowEngine = WorkflowEngine(fileActions: fileActions)
    }

    func start() async {
        do {
            let archive = try await persistence.load()
            pinnedShelves = archive.pinned.map(Self.reconciled)
            recentShelves = archive.recent.map(Self.reconciled).sorted { $0.updatedAt > $1.updatedAt }
            customActions = archive.customActions
            folderMonitorConfigurations = archive.folderMonitors
            history = archive.history.sorted { $0.createdAt > $1.createdAt }
            destinations = archive.destinations.isEmpty ? SmartRoutingService.defaultDestinations() : archive.destinations
            recipes = archive.recipes
            for builtIn in WorkflowRecipe.builtIns where !recipes.contains(where: { $0.name == builtIn.name && $0.isBuiltIn }) {
                recipes.append(builtIn)
            }
            suggestions = archive.suggestions
            smartCollections = archive.smartCollections.isEmpty ? SmartCollection.builtIns : archive.smartCollections
            removeExpiredContent()
            for shelf in pinnedShelves where !shelf.isParked { restore(shelf) }
            cleanTransientFiles()
            startExpirationTimer()
            Log.persistence.info("Restored \(self.pinnedShelves.count) pinned shelves")
        } catch {
            Log.persistence.error("Could not restore state: \(error.localizedDescription, privacy: .public)")
        }
    }

    @discardableResult
    func createShelf(
        near cursor: CGPoint = NSEvent.mouseLocation,
        reason: ShelfCreationReason = .keyboard,
        items: [ShelfItem] = [],
        pinAfterDrop: Bool = false
    ) -> UUID {
        let screen = ScreenGeometry.screen(containing: cursor)
        let location = reason == .shake ? DefaultShelfLocation.nearCursor : preferences.value.defaultShelfLocation
        let panelSize = ScreenGeometry.defaultShelfSize
        let origin = ScreenGeometry.origin(for: location, cursor: cursor, size: panelSize, screen: screen)
        let privacy = preferences.value.privacyModeEnabled
        let expirationMinutes = preferences.value.privacyAutoClearMinutes
        let shelf = Shelf(
            title: items.count == 1 ? items[0].displayName : (items.isEmpty ? "New Pocket" : "\(items.count) Items"),
            position: ShelfPoint(x: origin.x, y: origin.y),
            screenIdentifier: ScreenGeometry.identifier(for: screen),
            isPinned: pinAfterDrop && !items.isEmpty,
            items: items,
            shouldRemainOpenAfterOutboundDrag: preferences.value.keepShelfOpenAfterOutboundDrag,
            isPrivate: privacy,
            expiresAt: privacy && expirationMinutes > 0 ? .now.addingTimeInterval(Double(expirationMinutes) * 60) : nil,
            sourceBundleIdentifier: NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        )
        shelves.append(shelf)
        if shelf.isPinned { syncPinned(shelf) }
        activeShelfID = shelf.id
        showPanel(for: shelf.id, animated: reason != .restored)
        saveSoon()
        Log.shelf.info("Created shelf \(shelf.id.uuidString, privacy: .public) with \(items.count) items")
        return shelf.id
    }

    func restore(_ archivedShelf: Shelf) {
        var shelf = Self.reconciled(archivedShelf)
        shelf.isParked = false
        shelf.lastOpenedAt = .now
        shelf.updatedAt = .now
        guard !shelves.contains(where: { $0.id == shelf.id }) else {
            showPanel(for: shelf.id, animated: false)
            return
        }
        shelves.append(shelf)
        if shelf.isPinned { syncPinned(shelf) }
        activeShelfID = shelf.id
        showPanel(for: shelf.id, animated: false)
    }

    func shelf(withID id: UUID) -> Shelf? { shelves.first(where: { $0.id == id }) }

    func setDropTargeted(_ targeted: Bool, shelfID: UUID) {
        if targeted { dropTargetedShelfIDs.insert(shelfID) }
        else { dropTargetedShelfIDs.remove(shelfID) }
    }

    func addItems(_ items: [ShelfItem], to shelfID: UUID, pinAfterDrop: Bool = false) {
        guard !items.isEmpty, let index = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        let existing = Set(shelves[index].items.compactMap { $0.sourceURL?.standardizedFileURL.path })
        let unique = items.filter { item in
            guard let path = item.sourceURL?.standardizedFileURL.path else { return true }
            return !existing.contains(path)
        }
        shelves[index].items.append(contentsOf: unique)
        if pinAfterDrop { shelves[index].isPinned = true }
        shelves[index].updatedAt = .now
        if ["New Shelf", "New Pocket"].contains(shelves[index].title) {
            shelves[index].title = shelves[index].items.count == 1 ? shelves[index].items[0].displayName : "\(shelves[index].items.count) Items"
        }
        syncPinned(shelves[index])
        setDropTargeted(false, shelfID: shelfID)
        if orbitShelfIDs.remove(shelfID) != nil {
            orbitIntents.removeValue(forKey: shelfID)
            orbitPreviews.removeValue(forKey: shelfID)
            panelControllers[shelfID]?.setOrbitExpanded(false)
        }
        saveSoon()
        NSSound(named: "Tink")?.play()
    }

    func saveShelfAsZip(_ shelfID: UUID) {
        guard let shelf = shelf(withID: shelfID), !shelf.items.isEmpty else {
            NSSound.beep()
            return
        }
        let panel = NSSavePanel()
        panel.title = "Save Pocket as ZIP"
        panel.prompt = "Create ZIP"
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.zip]
        let baseName = shelf.items.count == 1
            ? (shelf.items[0].displayName as NSString).deletingPathExtension
            : (shelf.title == "New Pocket" ? "GrorPo Items" : shelf.title)
        panel.nameFieldStringValue = FilenameUtilities.sanitized("\(baseName).zip")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        operationReceipts[shelfID] = OperationReceipt(
            title: "Creating ZIP…",
            detail: destination.deletingLastPathComponent().path,
            tone: .warning
        )
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let output = try await fileActions.createZip(from: shelf.items, to: destination)
                operationReceipts[shelfID] = OperationReceipt(
                    title: "ZIP saved",
                    detail: output.path,
                    tone: .success
                )
            } catch {
                operationReceipts[shelfID] = OperationReceipt(
                    title: "Couldn’t create ZIP",
                    detail: error.localizedDescription,
                    tone: .failure
                )
            }
        }
    }

    func removeItem(_ itemID: UUID, from shelfID: UUID) {
        removeItems([itemID], from: shelfID)
    }

    func removeItems(_ itemIDs: Set<UUID>, from shelfID: UUID) {
        guard !itemIDs.isEmpty,
              let shelfIndex = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        let result = ShelfItemRemoval.split(shelves[shelfIndex].items, removing: itemIDs)
        guard !result.removed.isEmpty else { return }
        shelves[shelfIndex].items = result.kept
        result.removed.forEach(transientStore.removeIfTemporary)
        shelves[shelfIndex].updatedAt = .now
        syncPinned(shelves[shelfIndex])
        if shelves[shelfIndex].items.isEmpty, preferences.value.autoCloseEmptyShelf {
            closeShelf(shelfID)
            return
        }
        saveSoon()
    }

    func clearShelf(_ shelfID: UUID) {
        guard let index = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        shelves[index].items.forEach(transientStore.removeIfTemporary)
        shelves[index].items.removeAll()
        shelves[index].updatedAt = .now
        syncPinned(shelves[index])
        saveSoon()
    }

    func renameShelf(_ shelfID: UUID, title: String) {
        mutateShelf(shelfID) { $0.title = String(title.prefix(120)) }
    }

    func setAccent(_ shelfID: UUID, accent: ShelfAccent) {
        mutateShelf(shelfID) { $0.accentStyle = accent }
    }

    func togglePin(_ shelfID: UUID) {
        mutateShelf(shelfID) { $0.isPinned.toggle() }
        guard let shelf = shelf(withID: shelfID) else { return }
        if shelf.isPinned { syncPinned(shelf) }
        else { pinnedShelves.removeAll { $0.id == shelfID } }
        saveSoon()
    }

    func dock(_ shelfID: UUID, edge: ShelfDockEdge?) {
        mutateShelf(shelfID) {
            $0.isDocked = edge != nil
            $0.dockEdge = edge
        }
        panelControllers[shelfID]?.setDockEdge(edge)
    }

    func closeShelf(_ shelfID: UUID) {
        guard let index = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        let shelf = shelves.remove(at: index)
        panelControllers.removeValue(forKey: shelfID)?.close()
        dropTargetedShelfIDs.remove(shelfID)
        orbitShelfIDs.remove(shelfID)
        orbitIntents.removeValue(forKey: shelfID)
        orbitPreviews.removeValue(forKey: shelfID)
        operationReceipts.removeValue(forKey: shelfID)
        if shelf.isPinned {
            syncPinned(shelf)
        } else if !shelf.items.isEmpty {
            recentShelves.removeAll { $0.id == shelf.id }
            recentShelves.insert(shelf, at: 0)
            trimRecents()
        }
        if activeShelfID == shelfID { activeShelfID = shelves.last?.id }
        saveSoon()
    }

    func closeAllShelves() {
        for id in shelves.map(\.id) { closeShelf(id) }
    }

    func showAllShelves() {
        for shelf in shelves { showPanel(for: shelf.id, animated: false) }
    }

    func handleOutboundDrag(from shelfID: UUID, operation: NSDragOperation, shiftHeld: Bool) {
        guard operation != [], let shelf = shelf(withID: shelfID) else { return }
        let shouldKeep = shiftHeld || preferences.value.keepShelfOpenAfterOutboundDrag || shelf.shouldRemainOpenAfterOutboundDrag || shelf.isPinned
        if !shouldKeep { closeShelf(shelfID) }
    }

    func updatePosition(for shelfID: UUID, origin: CGPoint, screen: NSScreen?) {
        guard let index = shelves.firstIndex(where: { $0.id == shelfID }) else { return }
        shelves[index].position = ShelfPoint(x: origin.x, y: origin.y)
        shelves[index].screenIdentifier = screen.map(ScreenGeometry.identifier)
        shelves[index].updatedAt = .now
        syncPinned(shelves[index])
        saveSoon()
    }

    func reconcileScreenLayout() {
        for (id, controller) in panelControllers {
            controller.clampToVisibleScreens()
            if let origin = controller.window?.frame.origin {
                updatePosition(for: id, origin: origin, screen: controller.window?.screen)
            }
        }
    }

    func createShelfFromClipboard() {
        let pasteboard = NSPasteboard.general
        let shelfID = createShelf(reason: .clipboard)
        let importer = DropImporter(transientStore: transientStore)
        Task { @MainActor [weak self] in
            let items = await importer.importPasteboard(pasteboard)
            guard let self else { return }
            if items.isEmpty { NSSound.beep() }
            else { addItems(items, to: shelfID) }
        }
    }

    func previewShelf(_ shelfID: UUID) {
        guard let shelf = shelf(withID: shelfID) else { return }
        quickLook.present(items: shelf.items)
    }

    func showDetails(for shelfID: UUID) {
        guard shelf(withID: shelfID) != nil else { return }
        showPanel(for: shelfID, animated: false)
        panelControllers[shelfID]?.showDetail()
    }

    func promptToRenameItem(_ itemID: UUID, in shelfID: UUID) {
        guard let shelfIndex = shelves.firstIndex(where: { $0.id == shelfID }),
              let itemIndex = shelves[shelfIndex].items.firstIndex(where: { $0.id == itemID }) else { return }
        let item = shelves[shelfIndex].items[itemIndex]
        let alert = NSAlert()
        alert.messageText = "Rename Item"
        alert.informativeText = "The file itself will be renamed. Existing files are never overwritten."
        alert.addButton(withTitle: "Rename")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: item.displayName)
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 24)
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                let url = try await fileActions.rename(item, to: field.stringValue)
                var updated = try FileReferenceService.makeItem(for: url, isTemporary: item.isTemporary)
                updated.id = item.id
                updated.originalURLString = item.originalURLString
                guard let currentShelfIndex = shelves.firstIndex(where: { $0.id == shelfID }),
                      let currentItemIndex = shelves[currentShelfIndex].items.firstIndex(where: { $0.id == itemID }) else { return }
                shelves[currentShelfIndex].items[currentItemIndex] = updated
                shelves[currentShelfIndex].updatedAt = .now
                syncPinned(shelves[currentShelfIndex])
                saveSoon()
            } catch {
                let failure = NSAlert(error: error)
                failure.runModal()
            }
        }
    }

    func moveItemToTrash(_ itemID: UUID, from shelfID: UUID) {
        guard let item = shelf(withID: shelfID)?.items.first(where: { $0.id == itemID }) else { return }
        fileActions.moveToTrash([item]) { [weak self] error in
            guard let self else { return }
            if let error {
                NSAlert(error: error).runModal()
            } else {
                removeItem(itemID, from: shelfID)
            }
        }
    }

    func addCustomAction(_ action: CustomAction) {
        customActions.append(action)
        saveSoon()
    }

    func removeCustomAction(_ id: UUID) {
        customActions.removeAll { $0.id == id }
        saveSoon()
    }

    func setCustomActionEnabled(_ id: UUID, enabled: Bool) {
        guard let index = customActions.firstIndex(where: { $0.id == id }) else { return }
        customActions[index].enabled = enabled
        saveSoon()
    }

    func addFolderMonitor(_ configuration: FolderMonitorConfiguration) {
        folderMonitorConfigurations.append(configuration)
        saveSoon()
        AppEnvironment.shared.folderMonitorCenter.reload()
    }

    func removeFolderMonitor(_ id: UUID) {
        folderMonitorConfigurations.removeAll { $0.id == id }
        saveSoon()
        AppEnvironment.shared.folderMonitorCenter.reload()
    }

    func isOrbitPresented(_ shelfID: UUID) -> Bool { orbitShelfIDs.contains(shelfID) }

    func initialPanelSize(for shelfID: UUID) -> CGSize {
        isOrbitPresented(shelfID) ? ScreenGeometry.orbitSize : ScreenGeometry.defaultShelfSize
    }

    func orbitIntent(for shelfID: UUID) -> OrbitIntent { orbitIntents[shelfID] ?? .keep }

    func orbitPreview(for shelfID: UUID) -> OrbitDropPreview { orbitPreviews[shelfID] ?? .empty }

    func setOrbitDropState(shelfID: UUID, intent: OrbitIntent, preview: OrbitDropPreview) {
        guard orbitShelfIDs.contains(shelfID) else { return }
        orbitIntents[shelfID] = intent
        orbitPreviews[shelfID] = preview
        setDropTargeted(true, shelfID: shelfID)
    }

    func clearOrbitDropState(shelfID: UUID) {
        orbitIntents[shelfID] = .keep
        orbitPreviews[shelfID] = .empty
        setDropTargeted(false, shelfID: shelfID)
    }

    func dismissReceipt(for shelfID: UUID) {
        operationReceipts.removeValue(forKey: shelfID)
    }

    func recommendedDestination(for shelfID: UUID, items: [ShelfItem] = []) -> DestinationProfile? {
        guard preferences.value.smartRoutingEnabled else { return destinations.first }
        let sourceBundle = shelf(withID: shelfID)?.sourceBundleIdentifier
        let sourceParents = Set(items.compactMap { FileReferenceService.resolve($0).url?.deletingLastPathComponent().standardizedFileURL.path })
        let candidates = destinations.filter { !sourceParents.contains($0.resolvedURL.standardizedFileURL.path) }
        return SmartRoutingService.best(
            destinations: candidates.isEmpty ? destinations : candidates,
            items: items,
            sourceBundleIdentifier: sourceBundle
        )
    }

    func recommendedDestination(for shelfID: UUID, preview: OrbitDropPreview) -> DestinationProfile? {
        let previewItems = preview.contentTypeIdentifiers.enumerated().map { index, identifier in
            let sourceURL = preview.sourceURLs.indices.contains(index) ? preview.sourceURLs[index] : nil
            return ShelfItem(
                kind: identifier == UTType.folder.identifier ? .folder : .localFile,
                sourceURL: sourceURL,
                contentTypeIdentifier: identifier,
                displayName: sourceURL?.lastPathComponent ?? preview.displayNames.first ?? "Dragged item"
            )
        }
        return recommendedDestination(for: shelfID, items: previewItems)
    }

    func handleOrbitDrop(_ items: [ShelfItem], onto shelfID: UUID, intent: OrbitIntent) async {
        guard !items.isEmpty, let shelf = shelf(withID: shelfID) else {
            clearOrbitDropState(shelfID: shelfID)
            NSSound.beep()
            return
        }
        let sourceURLs = items.compactMap { FileReferenceService.resolve($0).url }

        switch intent {
        case .keep:
            addItems(items, to: shelfID)
            record(collectionEntry(for: items, sourceURLs: sourceURLs, shelf: shelf), receiptFor: shelfID)

        case .transform:
            addItems(items, to: shelfID)
            guard preferences.value.showInstantActions else {
                record(collectionEntry(for: items, sourceURLs: sourceURLs, shelf: shelf), receiptFor: shelfID)
                return
            }
            let recipe = items.contains(where: { $0.contentType.conforms(to: .image) })
                ? (recipes.first(where: { $0.name == "Share-ready Images" }) ?? WorkflowRecipe.builtIns[0])
                : (recipes.first(where: { $0.name == "Archive Bundle" }) ?? WorkflowRecipe.builtIns[1])
            do {
                try await runRecipe(recipe.id, on: items, shelfID: shelfID, operation: .transform)
            } catch {
                record(collectionEntry(for: items, sourceURLs: sourceURLs, shelf: shelf), receiptFor: nil)
                operationReceipts[shelfID] = OperationReceipt(
                    title: "Transform failed",
                    detail: error.localizedDescription,
                    tone: .failure
                )
            }

        case .route:
            guard let destination = recommendedDestination(for: shelfID, items: items) else {
                addItems(items, to: shelfID)
                record(collectionEntry(for: items, sourceURLs: sourceURLs, shelf: shelf), receiptFor: nil)
                operationReceipts[shelfID] = OperationReceipt(
                    title: "Choose a route first",
                    detail: "Add a destination in the Pocket Library.",
                    tone: .warning
                )
                return
            }
            addItems(items, to: shelfID)
            do {
                let outputs = try await fileActions.copy(items, to: destination.resolvedURL)
                registerUse(of: destination, with: items, sourceBundleIdentifier: shelf.sourceBundleIdentifier)
                let entry = DragHistoryEntry(
                    operation: .copy,
                    title: "Routed to \(destination.title)",
                    sourceURLs: sourceURLs,
                    outputURLs: outputs,
                    destinationURL: destination.resolvedURL,
                    shelfID: shelfID,
                    itemIDs: [],
                    contentTypeIdentifiers: items.map(\.contentTypeIdentifier),
                    sourceBundleIdentifier: shelf.sourceBundleIdentifier
                )
                record(entry, receiptFor: shelfID)
            } catch {
                record(collectionEntry(for: items, sourceURLs: sourceURLs, shelf: shelf), receiptFor: nil)
                operationReceipts[shelfID] = OperationReceipt(
                    title: "Route failed",
                    detail: error.localizedDescription,
                    tone: .failure
                )
            }
        }
    }

    func runRecipe(
        _ recipeID: UUID,
        on items: [ShelfItem],
        shelfID: UUID?,
        operation: DragHistoryOperation = .recipe
    ) async throws {
        guard let recipeIndex = recipes.firstIndex(where: { $0.id == recipeID }) else {
            throw FileActionError.processFailed("The selected recipe is no longer available.")
        }
        let recipe = recipes[recipeIndex]
        let result = try await workflowEngine.run(recipe, items: items)
        var newItemIDs: [UUID] = []
        if let shelfID {
            let newItems = result.outputURLs.compactMap { try? FileReferenceService.makeItem(for: $0) }
            newItemIDs = newItems.map(\.id)
            addItems(newItems, to: shelfID)
        }
        recipes[recipeIndex].runCount += 1
        recipes[recipeIndex].lastRunAt = .now
        let recordedOperation: DragHistoryOperation = recipe.steps.contains(where: { $0.kind == .moveTo }) ? .move : operation
        let entry = DragHistoryEntry(
            operation: recordedOperation,
            title: result.summary,
            sourceURLs: items.compactMap { FileReferenceService.resolve($0).url },
            outputURLs: result.outputURLs,
            shelfID: shelfID,
            itemIDs: newItemIDs,
            contentTypeIdentifiers: items.map(\.contentTypeIdentifier),
            sourceBundleIdentifier: shelfID.flatMap { shelf(withID: $0)?.sourceBundleIdentifier }
        )
        record(entry, receiptFor: shelfID)
    }

    func routeItems(_ items: [ShelfItem], to destinationID: UUID, from shelfID: UUID) async throws {
        guard let destination = destinations.first(where: { $0.id == destinationID }),
              let shelf = shelf(withID: shelfID) else {
            throw FileActionError.processFailed("The selected destination is no longer available.")
        }
        let outputs = try await fileActions.copy(items, to: destination.resolvedURL)
        registerUse(of: destination, with: items, sourceBundleIdentifier: shelf.sourceBundleIdentifier)
        let entry = DragHistoryEntry(
            operation: .copy,
            title: "Routed to \(destination.title)",
            sourceURLs: items.compactMap { FileReferenceService.resolve($0).url },
            outputURLs: outputs,
            destinationURL: destination.resolvedURL,
            shelfID: shelfID,
            itemIDs: [],
            contentTypeIdentifiers: items.map(\.contentTypeIdentifier),
            sourceBundleIdentifier: shelf.sourceBundleIdentifier
        )
        record(entry, receiptFor: shelfID)
    }

    func undoLastOperation() {
        guard let entry = history.first(where: \.isUndoable) else { NSSound.beep(); return }
        undoHistoryEntry(entry.id)
    }

    func undoHistoryEntry(_ id: UUID) {
        guard let index = history.firstIndex(where: { $0.id == id }), history[index].isUndoable else { return }
        let entry = history[index]
        if entry.operation == .collect, let shelfID = entry.shelfID {
            for itemID in entry.itemIDs { removeItem(itemID, from: shelfID) }
            history[index].undoneAt = .now
            saveSoon()
            return
        }

        let urls = entry.outputURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        Task { @MainActor [weak self] in
            do {
                try await Task.detached(priority: .userInitiated) {
                    for url in urls {
                        var resultingURL: NSURL?
                        try FileManager.default.trashItem(at: url, resultingItemURL: &resultingURL)
                    }
                }.value
                guard let self, let newIndex = self.history.firstIndex(where: { $0.id == id }) else { return }
                self.history[newIndex].undoneAt = .now
                if let shelfID = entry.shelfID {
                    for itemID in entry.itemIDs { self.removeItem(itemID, from: shelfID) }
                }
                self.saveSoon()
            } catch {
                if let shelfID = entry.shelfID {
                    self?.operationReceipts[shelfID] = OperationReceipt(
                        title: "Couldn’t undo",
                        detail: error.localizedDescription,
                        tone: .failure
                    )
                }
            }
        }
    }

    func parkShelf(_ shelfID: UUID) {
        guard let shelf = shelf(withID: shelfID) else { return }
        mutateShelf(shelfID) { $0.isParked = true }
        record(DragHistoryEntry(
            operation: .park,
            title: "Parked \(shelf.displayTitle) for later",
            sourceURLs: shelf.items.compactMap { FileReferenceService.resolve($0).url },
            outputURLs: [],
            shelfID: shelfID,
            itemIDs: shelf.items.map(\.id),
            contentTypeIdentifiers: shelf.items.map(\.contentTypeIdentifier),
            sourceBundleIdentifier: shelf.sourceBundleIdentifier
        ), receiptFor: nil)
        closeShelf(shelfID)
    }

    func resumeLatestParked() {
        if let index = recentShelves.firstIndex(where: { $0.isParked }) {
            var shelf = recentShelves.remove(at: index)
            shelf.isParked = false
            restore(shelf)
            saveSoon()
        } else if let index = pinnedShelves.firstIndex(where: { $0.isParked }) {
            var shelf = pinnedShelves[index]
            shelf.isParked = false
            pinnedShelves[index] = shelf
            restore(shelf)
            saveSoon()
        } else {
            NSSound.beep()
        }
    }

    func resumeParked(_ shelfID: UUID) {
        if let index = recentShelves.firstIndex(where: { $0.id == shelfID && $0.isParked }) {
            var shelf = recentShelves.remove(at: index)
            shelf.isParked = false
            restore(shelf)
            saveSoon()
        } else if let index = pinnedShelves.firstIndex(where: { $0.id == shelfID && $0.isParked }) {
            var shelf = pinnedShelves[index]
            shelf.isParked = false
            pinnedShelves[index] = shelf
            restore(shelf)
            saveSoon()
        }
    }

    func toggleGlobalPrivacyMode() {
        preferences.value.privacyModeEnabled.toggle()
    }

    func togglePrivacy(for shelfID: UUID) {
        let autoClear = preferences.value.privacyAutoClearMinutes
        mutateShelf(shelfID) {
            $0.isPrivate.toggle()
            $0.expiresAt = $0.isPrivate && autoClear > 0 ? .now.addingTimeInterval(Double(autoClear) * 60) : nil
        }
    }

    func isPrivacyEnabled(for shelfID: UUID) -> Bool {
        preferences.value.privacyModeEnabled || shelf(withID: shelfID)?.isPrivate == true
    }

    func setPocketPurpose(_ shelfID: UUID, purpose: String?) {
        mutateShelf(shelfID) { $0.purpose = purpose?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty }
    }

    func addDestination(_ url: URL, title: String? = nil) {
        let normalized = url.standardizedFileURL.path
        guard !destinations.contains(where: { $0.folderURL.standardizedFileURL.path == normalized }) else { return }
        let bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        destinations.append(DestinationProfile(title: title ?? url.lastPathComponent, folderURL: url, bookmarkData: bookmark))
        saveSoon()
    }

    func removeDestination(_ id: UUID) {
        destinations.removeAll { $0.id == id }
        saveSoon()
    }

    func promptToAddDestination() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Route Destination"
        panel.prompt = "Add Destination"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        addDestination(url)
    }

    func setDestinationFavorite(_ id: UUID, favorite: Bool) {
        guard let index = destinations.firstIndex(where: { $0.id == id }) else { return }
        destinations[index].isFavorite = favorite
        saveSoon()
    }

    func setSmartCollectionEnabled(_ id: UUID, enabled: Bool) {
        guard let index = smartCollections.firstIndex(where: { $0.id == id }) else { return }
        smartCollections[index].enabled = enabled
        saveSoon()
        AppEnvironment.shared.smartCollectionMonitorCenter.reload()
    }

    func addSmartCollection(_ collection: SmartCollection) {
        smartCollections.append(collection)
        saveSoon()
        AppEnvironment.shared.smartCollectionMonitorCenter.reload()
    }

    func promptToAddSmartCollection() {
        let panel = NSOpenPanel()
        panel.title = "Choose a Folder for the Smart Collection"
        panel.prompt = "Create Collection"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let bookmark = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        addSmartCollection(SmartCollection(
            name: url.lastPathComponent,
            source: .customFolder,
            folderURL: url,
            bookmarkData: bookmark,
            enabled: true
        ))
    }

    func removeSmartCollection(_ id: UUID) {
        smartCollections.removeAll { $0.id == id }
        saveSoon()
        AppEnvironment.shared.smartCollectionMonitorCenter.reload()
    }

    func collect(_ items: [ShelfItem], using collection: SmartCollection) {
        let existingID = collection.appendToLatestPocket
            ? shelves.last(where: { $0.purpose == collection.name })?.id
            : nil
        if let existingID {
            addItems(items, to: existingID)
        } else {
            let id = createShelf(reason: .folderMonitor, items: items)
            mutateShelf(id) {
                $0.title = collection.name
                $0.purpose = collection.name
                $0.isPrivate = collection.privacyMode
                $0.expiresAt = collection.autoExpireMinutes > 0
                    ? .now.addingTimeInterval(Double(collection.autoExpireMinutes) * 60)
                    : nil
            }
        }
    }

    func acceptSuggestion(_ id: UUID) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        suggestions[index].state = .accepted
        recipes.append(suggestions[index].proposedRecipe)
        saveSoon()
    }

    func dismissSuggestion(_ id: UUID) {
        guard let index = suggestions.firstIndex(where: { $0.id == id }) else { return }
        suggestions[index].state = .dismissed
        saveSoon()
    }

    func removeRecipe(_ id: UUID) {
        recipes.removeAll { $0.id == id && !$0.isBuiltIn }
        saveSoon()
    }

    func createCopyRecipe(for destinationID: UUID) {
        guard let destination = destinations.first(where: { $0.id == destinationID }) else { return }
        let path = destination.resolvedURL.path
        guard !recipes.contains(where: {
            $0.steps.count == 1 && $0.steps[0].kind == .copyTo && $0.steps[0].parameters["destinationPath"] == path
        }) else { return }
        recipes.append(WorkflowRecipe(
            name: "Route to \(destination.title)",
            detail: "Copy items to \(destination.title) with collision-safe names",
            symbolName: "arrow.triangle.branch",
            steps: [WorkflowStep(kind: .copyTo, parameters: ["destinationPath": path])]
        ))
        saveSoon()
    }

    func clearHistory() {
        history.removeAll()
        saveSoon()
    }

    func promptForPocketPurpose(_ shelfID: UUID) {
        guard let shelf = shelf(withID: shelfID) ?? (pinnedShelves + recentShelves).first(where: { $0.id == shelfID }) else { return }
        let alert = NSAlert()
        alert.messageText = "Name This Pocket"
        alert.informativeText = "Use a short purpose such as “Client delivery” or “Presentation assets”."
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        let field = NSTextField(string: shelf.purpose ?? shelf.displayTitle)
        field.placeholderString = "Pocket purpose"
        field.frame = CGRect(x: 0, y: 0, width: 300, height: 24)
        alert.accessoryView = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        if self.shelf(withID: shelfID) == nil { restore(shelf) }
        let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        renameShelf(shelfID, title: value.isEmpty ? "New Pocket" : value)
        setPocketPurpose(shelfID, purpose: value)
    }

    func showOrbitLibrary() {
        if libraryController == nil { libraryController = OrbitLibraryWindowController(manager: self) }
        libraryController?.showWindow(nil)
        libraryController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func openScreenshotTextNoteIfPresent(for screenshotURL: URL) async {
        guard preferences.value.screenshotTextNoteEnabled else { return }
        var lastError: Error?
        for delay in [150, 350] {
            do { try await Task.sleep(for: .milliseconds(delay)) }
            catch { return }
            guard preferences.value.screenshotTextNoteEnabled else { return }
            guard let item = try? FileReferenceService.makeItem(for: screenshotURL) else { continue }
            do {
                let recognizedResult = try await fileActions.recognizeScreenshotText(from: item)
                let text = ScreenshotTextRecognition.normalized(recognizedResult.text)
                guard preferences.value.screenshotTextNoteEnabled,
                      ScreenshotTextRecognition.isMeaningful(text) else { return }
                presentScreenshotTextNote(
                    ScreenshotOCRResult(text: text, sensitiveRegions: recognizedResult.sensitiveRegions),
                    screenshotURL: screenshotURL
                )
                return
            } catch {
                lastError = error
            }
        }
        if let lastError {
            Log.fileActions.error("Screenshot text recognition failed: \(lastError.localizedDescription, privacy: .public)")
        }
    }

    private func presentScreenshotTextNote(_ result: ScreenshotOCRResult, screenshotURL: URL) {
        let controllerID = UUID()
        let controller = ScreenshotTextNoteWindowController(
            id: controllerID,
            screenshotURL: screenshotURL,
            recognizedResult: result,
            privacyShieldEnabled: preferences.value.privacyShieldEnabled,
            privacyShieldIncludesAddresses: preferences.value.privacyShieldIncludesAddresses,
            ocrActionsEnabled: preferences.value.ocrActionsEnabled,
            onAddToPocket: { [weak self] editedText in
                guard let self else { throw ScreenshotTextNoteError.appUnavailable }
                try self.createPocketFromScreenshotText(editedText, sourceURL: screenshotURL)
            },
            onClose: { [weak self] id in
                self?.screenshotTextNoteControllers.removeValue(forKey: id)
            }
        )
        screenshotTextNoteControllers[controllerID] = controller
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func createPocketFromScreenshotText(_ text: String, sourceURL: URL) throws {
        let normalized = ScreenshotTextRecognition.normalized(text)
        guard ScreenshotTextRecognition.isMeaningful(normalized) else {
            throw ScreenshotTextNoteError.emptyNote
        }
        let noteTitle = ScreenshotTextRecognition.noteTitle(from: normalized)
        let filename = FilenameUtilities.sanitized("\(noteTitle).txt")
        let noteURL = try transientStore.store(data: Data(normalized.utf8), suggestedName: filename)
        var item = try FileReferenceService.makeItem(for: noteURL, isTemporary: true)
        item.kind = .plainText
        item.displayName = noteTitle
        let shelfID = createShelf(reason: .screenshot, items: [item])
        mutateShelf(shelfID) {
            $0.title = noteTitle
            $0.purpose = "Text from \(sourceURL.lastPathComponent)"
        }
    }

    func saveNow() async {
        let archive = currentArchive()
        do { try await persistence.save(archive) }
        catch { Log.persistence.error("Could not save state: \(error.localizedDescription, privacy: .public)") }
    }

#if DEBUG
    var debugActiveShelfFrame: String {
        guard let activeShelfID, let frame = panelControllers[activeShelfID]?.window?.frame else { return "None" }
        return "x \(Int(frame.origin.x)), y \(Int(frame.origin.y)), \(Int(frame.width))×\(Int(frame.height))"
    }

    var debugActiveDisplay: String {
        guard let activeShelfID else { return "None" }
        return panelControllers[activeShelfID]?.window?.screen?.localizedName ?? "Unavailable"
    }
#endif

    private func mutateShelf(_ id: UUID, mutation: (inout Shelf) -> Void) {
        guard let index = shelves.firstIndex(where: { $0.id == id }) else { return }
        mutation(&shelves[index])
        shelves[index].updatedAt = .now
        syncPinned(shelves[index])
        saveSoon()
    }

    private func showPanel(for shelfID: UUID, animated: Bool) {
        guard shelf(withID: shelfID) != nil else { return }
        if let existing = panelControllers[shelfID] {
            existing.show(animated: animated)
            return
        }
        let controller = ShelfPanelController(shelfID: shelfID, manager: self)
        panelControllers[shelfID] = controller
        controller.show(animated: animated)
    }

    private func syncPinned(_ shelf: Shelf) {
        guard shelf.isPinned else { return }
        pinnedShelves.removeAll { $0.id == shelf.id }
        pinnedShelves.append(shelf)
        pinnedShelves.sort { $0.updatedAt > $1.updatedAt }
    }

    private func trimRecents() {
        let removed = recentShelves.count > 12 ? Array(recentShelves.dropFirst(12)) : []
        recentShelves = Array(recentShelves.prefix(12))
        removed.flatMap(\.items).forEach(transientStore.removeIfTemporary)
    }

    private func saveSoon() {
        let archive = currentArchive()
        let persistence = persistence
        Task { try? await persistence.save(archive) }
    }

    private func currentArchive() -> ShelfArchive {
        ShelfArchive(
            pinned: pinnedShelves,
            recent: recentShelves,
            customActions: customActions,
            folderMonitors: folderMonitorConfigurations,
            history: history,
            destinations: destinations,
            recipes: recipes,
            suggestions: suggestions,
            smartCollections: smartCollections
        )
    }

    private func record(_ entry: DragHistoryEntry, receiptFor shelfID: UUID?) {
        history.insert(entry, at: 0)
        history = Array(history.prefix(max(10, preferences.value.historyLimit)))
        if let shelfID {
            let detail: String
            if entry.operation == .move {
                detail = "This Recipe moved source files and cannot be undone from GrorPo."
            } else {
                detail = entry.destinationURL.map { "Destination: \($0.lastPathComponent)" } ?? "Original files remain unchanged."
            }
            operationReceipts[shelfID] = OperationReceipt(
                title: entry.title,
                detail: detail,
                tone: .success,
                historyEntryID: entry.isUndoable ? entry.id : nil
            )
        }
        refreshSuggestions()
        saveSoon()
    }

    private func collectionEntry(for items: [ShelfItem], sourceURLs: [URL], shelf: Shelf) -> DragHistoryEntry {
        DragHistoryEntry(
            operation: .collect,
            title: "Kept \(items.count) item\(items.count == 1 ? "" : "s") in a Pocket",
            sourceURLs: sourceURLs,
            outputURLs: [],
            shelfID: shelf.id,
            itemIDs: items.map(\.id),
            contentTypeIdentifiers: items.map(\.contentTypeIdentifier),
            sourceBundleIdentifier: shelf.sourceBundleIdentifier
        )
    }

    private func registerUse(of destination: DestinationProfile, with items: [ShelfItem], sourceBundleIdentifier: String?) {
        guard let index = destinations.firstIndex(where: { $0.id == destination.id }) else { return }
        destinations[index].usageCount += 1
        destinations[index].lastUsedAt = .now
        destinations[index].contentTypeIdentifiers = Array(Set(destinations[index].contentTypeIdentifiers + items.map(\.contentTypeIdentifier)))
        if let sourceBundleIdentifier {
            destinations[index].sourceBundleIdentifiers = Array(Set(destinations[index].sourceBundleIdentifiers + [sourceBundleIdentifier]))
        }
    }

    private func refreshSuggestions() {
        guard preferences.value.workflowSuggestionsEnabled else { return }
        let fingerprints = Set(suggestions.map(\.fingerprint))
        suggestions.append(contentsOf: WorkflowSuggestionEngine.suggestions(from: history, existingFingerprints: fingerprints))
    }

    private func startExpirationTimer() {
        expirationTimer?.invalidate()
        expirationTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.removeExpiredContent() }
        }
    }

    private func removeExpiredContent() {
        let expiredOpenIDs = shelves.filter(\.isExpired).map(\.id)
        for id in expiredOpenIDs {
            panelControllers.removeValue(forKey: id)?.close()
            if let shelf = shelves.first(where: { $0.id == id }) {
                shelf.items.forEach(transientStore.removeIfTemporary)
            }
        }
        shelves.removeAll { $0.isExpired }
        pinnedShelves.removeAll { $0.isExpired }
        recentShelves.removeAll { $0.isExpired }
        if !expiredOpenIDs.isEmpty { saveSoon() }
    }

    private func cleanTransientFiles() {
        let allItems = (pinnedShelves + recentShelves + shelves).flatMap(\.items)
        transientStore.removeOrphans(referencedURLs: Set(allItems.compactMap { $0.isTemporary ? $0.sourceURL : nil }))
    }

    private static func reconciled(_ shelf: Shelf) -> Shelf {
        var copy = shelf
        copy.items = shelf.items.map(FileReferenceService.reconcile)
        return copy
    }
}
