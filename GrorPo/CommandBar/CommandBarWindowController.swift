import AppKit
import SwiftUI

@MainActor
final class CommandBarWindowController: NSWindowController {
    private let shelfID: UUID

    init(shelfID: UUID, manager: ShelfManager) {
        self.shelfID = shelfID
        let panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 420, height: 330),
            styleMask: [.titled, .fullSizeContentView, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "Pocket Commands"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.transient, .fullScreenAuxiliary]
        panel.contentView = NSHostingView(rootView: CommandBarView(shelfID: shelfID, manager: manager) { panel.close() })
        super.init(window: panel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func show(relativeTo parent: NSWindow?) {
        guard let window else { return }
        if let frame = parent?.frame {
            window.setFrameOrigin(CGPoint(x: frame.midX - window.frame.width / 2, y: frame.maxY - 42))
        } else {
            window.center()
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

private struct CommandDefinition: Identifiable {
    let id: String
    let title: String
    let detail: String
    let symbol: String
    let keywords: String
    let action: () -> Void
}

private struct CommandBarView: View {
    let shelfID: UUID
    @ObservedObject var manager: ShelfManager
    let dismiss: () -> Void
    @State private var query = ""
    @State private var selection = 0
    @State private var errorMessage: String?
    @FocusState private var searchFocused: Bool

    private var shelf: Shelf? { manager.shelf(withID: shelfID) }

    private var commands: [CommandDefinition] {
        guard let shelf else { return [] }
        let items = shelf.items
        var definitions = [
            CommandDefinition(id: "preview", title: "Quick Look", detail: "Preview the Pocket contents", symbol: "eye", keywords: "space preview") {
                manager.previewShelf(shelfID); dismiss()
            },
            CommandDefinition(id: "reveal", title: "Reveal in Finder", detail: "Show original items", symbol: "folder", keywords: "finder show") {
                manager.fileActions.reveal(items); dismiss()
            },
            CommandDefinition(id: "copy-path", title: "Copy Paths", detail: "Copy original file paths", symbol: "document.on.document", keywords: "clipboard path") {
                manager.fileActions.copyPaths(items); dismiss()
            },
            CommandDefinition(id: "share", title: "Share…", detail: "Use AirDrop, Mail, Messages, or another system service", symbol: "square.and.arrow.up", keywords: "airdrop mail messages") {
                manager.fileActions.share(items)
            },
            CommandDefinition(id: "zip", title: "Save as ZIP…", detail: "Choose a name and location", symbol: "archivebox", keywords: "compress archive save") {
                manager.saveShelfAsZip(shelfID)
                dismiss()
            },
            CommandDefinition(id: "pin", title: shelf.isPinned ? "Unpin Pocket" : "Pin Pocket", detail: "Keep this Pocket available", symbol: shelf.isPinned ? "pin.slash" : "pin", keywords: "favorite persist") {
                manager.togglePin(shelfID); dismiss()
            },
            CommandDefinition(id: "park", title: "Continue Later", detail: "Park this Pocket and resume it with ⌥⇧P", symbol: "pause.circle", keywords: "park resume later") {
                dismiss(); manager.parkShelf(shelfID)
            },
            CommandDefinition(id: "privacy", title: shelf.isPrivate ? "Show Pocket Contents" : "Hide Pocket Contents", detail: "Toggle privacy for this Pocket", symbol: shelf.isPrivate ? "eye" : "eye.slash", keywords: "private screen share hide") {
                manager.togglePrivacy(for: shelfID); dismiss()
            },
            CommandDefinition(id: "library", title: "Open Pocket Library", detail: "Manage history, Recipes, destinations, and Collections", symbol: "rectangle.stack", keywords: "history undo recipes destinations") {
                manager.showOrbitLibrary(); dismiss()
            },
            CommandDefinition(id: "dock-left", title: "Dock Left", detail: "Retract at the left screen edge", symbol: "dock.arrow.left.rectangle", keywords: "edge hide") {
                manager.dock(shelfID, edge: .left); dismiss()
            },
            CommandDefinition(id: "dock-right", title: "Dock Right", detail: "Retract at the right screen edge", symbol: "dock.arrow.right.rectangle", keywords: "edge hide") {
                manager.dock(shelfID, edge: .right); dismiss()
            },
            CommandDefinition(id: "clear", title: "Clear Pocket", detail: "Forget references; originals remain", symbol: "trash", keywords: "remove empty") {
                manager.clearShelf(shelfID); dismiss()
            },
            CommandDefinition(id: "close", title: "Close Pocket", detail: "Save it in Recents", symbol: "xmark.circle", keywords: "dismiss") {
                dismiss(); manager.closeShelf(shelfID)
            }
        ]
        if let image = items.first(where: { $0.kind == .image || $0.kind == .browserImage }) {
            definitions.insert(CommandDefinition(
                id: "resize-1920",
                title: "Resize Image to 1920 px",
                detail: "Create a new PNG; keep the original unchanged",
                symbol: "arrow.down.right.and.arrow.up.left",
                keywords: "image scale smaller"
            ) {
                Task { @MainActor in
                    do {
                        let url = try await manager.fileActions.resizeImage(item: image, maximumPixelSize: 1920)
                        manager.addItems([try FileReferenceService.makeItem(for: url)], to: shelfID)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            }, at: min(4, definitions.count))
            definitions.insert(CommandDefinition(
                id: "ocr",
                title: "Extract Text",
                detail: "Recognize text with Apple Vision and copy it",
                symbol: "text.viewfinder",
                keywords: "ocr vision copy"
            ) {
                Task { @MainActor in
                    do {
                        let text = try await manager.fileActions.extractText(from: image)
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(text, forType: .string)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            }, at: min(5, definitions.count))
        }
        let routeDefinitions = SmartRoutingService.ranked(
            destinations: manager.destinations,
            items: items,
            sourceBundleIdentifier: shelf.sourceBundleIdentifier
        ).prefix(4).map { destination in
            CommandDefinition(
                id: "route-\(destination.id.uuidString)",
                title: "Route to \(destination.title)",
                detail: "Copy with collision-safe naming",
                symbol: destination.isFavorite ? "star.fill" : "arrow.triangle.branch",
                keywords: "copy destination folder \(destination.title)"
            ) {
                Task { @MainActor in
                    do {
                        try await manager.routeItems(items, to: destination.id, from: shelfID)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            }
        }
        definitions.append(contentsOf: routeDefinitions)
        definitions.append(contentsOf: manager.recipes.filter(\.enabled).map { recipe in
            CommandDefinition(
                id: "recipe-\(recipe.id.uuidString)",
                title: recipe.name,
                detail: recipe.detail,
                symbol: recipe.symbolName,
                keywords: "recipe batch workflow automation"
            ) {
                Task { @MainActor in
                    do {
                        try await manager.runRecipe(recipe.id, on: items, shelfID: shelfID)
                        dismiss()
                    } catch { errorMessage = error.localizedDescription }
                }
            }
        })
        definitions.append(contentsOf: manager.customActions.filter(\.enabled).map { action in
            CommandDefinition(
                id: action.id.uuidString,
                title: action.name,
                detail: "Custom \(action.actionType.rawValue) action",
                symbol: action.symbolName,
                keywords: "custom action \(action.actionType.rawValue)"
            ) {
                runCustomAction(action, items: items)
            }
        })
        return definitions
    }

    private var filtered: [CommandDefinition] {
        guard !query.isEmpty else { return commands }
        let terms = query.lowercased().split(separator: " ")
        return commands.filter { command in
            let haystack = "\(command.title) \(command.detail) \(command.keywords)".lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "command")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
                TextField("Type a command", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .onSubmit { runSelected() }
                Text("⌘K")
                    .font(.caption.monospaced())
                    .foregroundStyle(.tertiary)
            }
            .padding(14)

            Divider()

            if let errorMessage {
                HStack {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    Text(errorMessage).lineLimit(2)
                    Spacer()
                    Button("Dismiss") { self.errorMessage = nil }
                }
                .padding(10)
                Divider()
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 3) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, command in
                            Button {
                                command.action()
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: command.symbol)
                                        .frame(width: 22)
                                        .symbolRenderingMode(.hierarchical)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(command.title).fontWeight(.medium)
                                        Text(command.detail).font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(index == selection ? Color.accentColor.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .id(index)
                        }
                    }
                    .padding(6)
                }
                .onChange(of: selection) { _, newValue in proxy.scrollTo(newValue) }
            }
        }
        .frame(minWidth: 380, minHeight: 280)
        .background(.regularMaterial)
        .onAppear { searchFocused = true }
        .onChange(of: query) { _, _ in selection = 0 }
        .onKeyPress(.upArrow) {
            selection = max(0, selection - 1); return .handled
        }
        .onKeyPress(.downArrow) {
            selection = min(max(0, filtered.count - 1), selection + 1); return .handled
        }
        .onKeyPress(.escape) { dismiss(); return .handled }
    }

    private func runSelected() {
        guard filtered.indices.contains(selection) else { return }
        filtered[selection].action()
    }

    private func runCustomAction(_ action: CustomAction, items: [ShelfItem]) {
        Task { @MainActor in
            do {
                switch action.actionType {
                case .zip:
                    let url = try await manager.fileActions.createZip(from: items)
                    manager.addItems([try FileReferenceService.makeItem(for: url)], to: shelfID)
                case .resizeImage:
                    guard let item = items.first else { throw FileActionError.noItems }
                    let size = Int(action.parameters["maximumPixelSize"] ?? "1920") ?? 1920
                    let url = try await manager.fileActions.resizeImage(item: item, maximumPixelSize: size)
                    manager.addItems([try FileReferenceService.makeItem(for: url)], to: shelfID)
                case .script:
                    guard let path = action.parameters["executable"] else { throw FileActionError.processFailed("The executable path is missing.") }
                    let argumentsData = Data((action.parameters["argumentsJSON"] ?? "[]").utf8)
                    let arguments = (try? JSONDecoder().decode([String].self, from: argumentsData)) ?? []
                    _ = try await manager.scriptRunner.run(executable: URL(fileURLWithPath: path), arguments: arguments, items: items)
                case .copyTo, .moveTo, .convertImage:
                    throw FileActionError.processFailed("This saved action needs destination or format parameters before it can run.")
                }
                dismiss()
            } catch { errorMessage = error.localizedDescription }
        }
    }
}
