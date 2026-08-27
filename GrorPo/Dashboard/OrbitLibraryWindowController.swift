import AppKit
import SwiftUI

@MainActor
final class OrbitLibraryWindowController: NSWindowController {
  init(manager: ShelfManager) {
    let window = NSWindow(
      contentRect: CGRect(x: 0, y: 0, width: 900, height: 600),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    window.title = "Pocket Library"
    window.toolbarStyle = .unified
    window.minSize = CGSize(width: 720, height: 480)
    window.contentView = NSHostingView(rootView: OrbitLibraryView(manager: manager))
    window.center()
    super.init(window: window)
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}

private enum OrbitLibrarySection: String, CaseIterable, Identifiable {
  case pockets = "Pockets"
  case history = "History & Undo"
  case recipes = "Recipes"
  case collections = "Smart Collections"
  case suggestions = "Suggestions"
  case destinations = "Destinations"
  case privacy = "Privacy"

  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .pockets: "shippingbox"
    case .history: "clock.arrow.trianglehead.counterclockwise.rotate.90"
    case .recipes: "square.stack.3d.up.badge.automatic"
    case .collections: "folder.badge.gearshape"
    case .suggestions: "sparkles"
    case .destinations: "arrow.triangle.branch"
    case .privacy: "hand.raised.fill"
    }
  }
}

private struct OrbitLibraryView: View {
  @ObservedObject var manager: ShelfManager
  @State private var selection: OrbitLibrarySection? = .pockets

  var body: some View {
    NavigationSplitView {
      List(OrbitLibrarySection.allCases, selection: $selection) { section in
        Label(section.rawValue, systemImage: section.symbol).tag(section)
      }
      .navigationTitle("GrorPo")
      .navigationSplitViewColumnWidth(min: 190, ideal: 220)
    } detail: {
      Group {
        switch selection ?? .pockets {
        case .pockets: pockets
        case .history: history
        case .recipes: recipes
        case .collections: collections
        case .suggestions: suggestions
        case .destinations: destinations
        case .privacy: privacy
        }
      }
      .navigationTitle(selection?.rawValue ?? "Pocket Library")
    }
    .frame(minWidth: 720, minHeight: 480)
  }

  private var allPockets: [Shelf] {
    var seen = Set<UUID>()
    return (manager.shelves + manager.pinnedShelves + manager.recentShelves).filter {
      seen.insert($0.id).inserted
    }
  }

  private var pockets: some View {
    Group {
      if allPockets.isEmpty {
        ContentUnavailableView(
          "No Pockets Yet",
          systemImage: "shippingbox",
          description: Text("Shake during a drag or press ⌥⇧Space to open a Drop Pocket.")
        )
      } else {
        List(allPockets) { pocket in
          HStack(spacing: 12) {
            Image(
              systemName: pocket.isPrivate
                ? "lock.fill" : (pocket.isParked ? "pause.circle.fill" : "shippingbox.fill")
            )
            .frame(width: 24)
            .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
              Text(
                pocket.isPrivate || manager.preferences.value.privacyModeEnabled
                  ? "Private Pocket" : pocket.displayTitle
              )
              .fontWeight(.medium)
              Text(
                pocket.isPrivate || manager.preferences.value.privacyModeEnabled
                  ? "Contents hidden"
                  : (pocket.purpose
                    ?? "\(pocket.items.count) item\(pocket.items.count == 1 ? "" : "s")")
              )
              .font(.caption)
              .foregroundStyle(.secondary)
            }
            Spacer()
            if pocket.isParked {
              Button("Resume") { manager.resumeParked(pocket.id) }
            } else if manager.shelf(withID: pocket.id) == nil {
              Button("Open") { manager.restore(pocket) }
            } else {
              Button("Show") { manager.showAllShelves() }
            }
            Menu("More", systemImage: "ellipsis.circle") {
              Button("Name or Describe…", systemImage: "pencil") {
                manager.promptForPocketPurpose(pocket.id)
              }
              Button(
                pocket.isPrivate ? "Show Contents" : "Hide Contents",
                systemImage: pocket.isPrivate ? "eye" : "eye.slash"
              ) {
                if manager.shelf(withID: pocket.id) == nil { manager.restore(pocket) }
                manager.togglePrivacy(for: pocket.id)
              }
              if manager.shelf(withID: pocket.id) != nil {
                Button("Continue Later", systemImage: "pause.circle") {
                  manager.parkShelf(pocket.id)
                }
              }
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
          }
          .padding(.vertical, 4)
        }
      }
    }
  }

  private var history: some View {
    Group {
      if manager.history.isEmpty {
        ContentUnavailableView(
          "No Drag History", systemImage: "clock",
          description: Text("Keep, Route, Transform, and Recipe operations appear here."))
      } else {
        List(manager.history) { entry in
          HStack(spacing: 12) {
            Image(systemName: historySymbol(entry.operation))
              .frame(width: 25)
              .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
              Text(entry.title).fontWeight(.medium)
              Text(entry.createdAt, style: .relative)
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            Spacer()
            if let destination = entry.destinationURL {
              Text(destination.lastPathComponent).font(.caption).foregroundStyle(.secondary)
            }
            if entry.isUndoable {
              Button("Undo") { manager.undoHistoryEntry(entry.id) }
            } else if entry.undoneAt != nil {
              Text("Undone").font(.caption).foregroundStyle(.secondary)
            }
          }
          .padding(.vertical, 4)
        }
        .toolbar {
          Button("Clear History", systemImage: "trash") { manager.clearHistory() }
        }
      }
    }
  }

  private var recipes: some View {
    Group {
      if manager.recipes.isEmpty {
        ContentUnavailableView(
          "No Recipes", systemImage: "wand.and.stars",
          description: Text("Recipes combine safe file actions into one repeatable workflow."))
      } else {
        List(manager.recipes) { recipe in
          HStack(spacing: 12) {
            Image(systemName: recipe.symbolName).frame(width: 26).symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
              HStack {
                Text(recipe.name).fontWeight(.medium)
                if recipe.isBuiltIn { Text("Built-in").font(.caption2).foregroundStyle(.secondary) }
              }
              Text(recipe.detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Run") {
              guard let shelfID = manager.activeShelfID, let shelf = manager.shelf(withID: shelfID)
              else { return }
              Task { try? await manager.runRecipe(recipe.id, on: shelf.items, shelfID: shelfID) }
            }
            .disabled(manager.activeShelfID == nil)
            if !recipe.isBuiltIn {
              Button("Delete", systemImage: "trash", role: .destructive) {
                manager.removeRecipe(recipe.id)
              }
              .labelStyle(.iconOnly)
            }
          }
          .padding(.vertical, 5)
        }
      }
    }
  }

  private var collections: some View {
    List {
      Section {
        ForEach(manager.smartCollections) { collection in
          HStack(spacing: 12) {
            Image(
              systemName: collection.source == .screenshots ? "camera.viewfinder" : "folder.fill"
            )
            .frame(width: 25)
            .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
              Text(collection.name).fontWeight(.medium)
              Text(collectionDescription(collection)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle(
              "Enabled",
              isOn: Binding(
                get: { collection.enabled },
                set: { manager.setSmartCollectionEnabled(collection.id, enabled: $0) }
              )
            )
            .labelsHidden()
            if collection.source == .customFolder {
              Button("Delete", systemImage: "trash", role: .destructive) {
                manager.removeSmartCollection(collection.id)
              }
              .labelStyle(.iconOnly)
            }
          }
          .padding(.vertical, 5)
        }
      } footer: {
        Text(
          "Collections monitor folders with file-system events. They never upload or move originals."
        )
      }
    }
    .toolbar {
      Button("Add Collection", systemImage: "plus") { manager.promptToAddSmartCollection() }
    }
  }

  private var suggestions: some View {
    let pending = manager.suggestions.filter { $0.state == .pending }
    return Group {
      if pending.isEmpty {
        ContentUnavailableView(
          "No Suggestions Yet",
          systemImage: "sparkles",
          description: Text("After three similar routes, GrorPo can propose a local Recipe.")
        )
      } else {
        List(pending) { suggestion in
          VStack(alignment: .leading, spacing: 8) {
            Label(suggestion.title, systemImage: "sparkles").font(.headline)
            Text(suggestion.reason).foregroundStyle(.secondary)
            HStack {
              Button("Create Recipe") { manager.acceptSuggestion(suggestion.id) }
                .buttonStyle(.borderedProminent)
              Button("Not Now") { manager.dismissSuggestion(suggestion.id) }
            }
          }
          .padding(.vertical, 8)
        }
      }
    }
  }

  private var destinations: some View {
    Group {
      if manager.destinations.isEmpty {
        ContentUnavailableView(
          "No Destinations", systemImage: "arrow.triangle.branch",
          description: Text("Add a folder to use it in Pocket routes and Recipes."))
      } else {
        List(manager.destinations) { destination in
          HStack(spacing: 12) {
            Image(systemName: destination.isFavorite ? "star.fill" : "folder.fill")
              .frame(width: 25)
              .foregroundStyle(destination.isFavorite ? .yellow : .secondary)
            VStack(alignment: .leading, spacing: 2) {
              Text(destination.title).fontWeight(.medium)
              Text(destination.folderURL.path).font(.caption).foregroundStyle(.secondary).lineLimit(
                1)
            }
            Spacer()
            Text("\(destination.usageCount) routes").font(.caption).foregroundStyle(.secondary)
            Button("Create Recipe", systemImage: "square.stack.3d.up.badge.automatic") {
              manager.createCopyRecipe(for: destination.id)
            }
            .labelStyle(.iconOnly)
            .help("Create a one-step copy Recipe for this destination")
            Button(
              destination.isFavorite ? "Unfavorite" : "Favorite",
              systemImage: destination.isFavorite ? "star.slash" : "star"
            ) {
              manager.setDestinationFavorite(destination.id, favorite: !destination.isFavorite)
            }.labelStyle(.iconOnly)
            Button("Remove", systemImage: "minus.circle", role: .destructive) {
              manager.removeDestination(destination.id)
            }
            .labelStyle(.iconOnly)
          }
          .padding(.vertical, 5)
        }
      }
    }
    .toolbar {
      Button("Add Destination", systemImage: "plus") { manager.promptToAddDestination() }
    }
  }

  private var privacy: some View {
    Form {
      Section("Privacy Mode") {
        Toggle(
          "Hide all Pocket names and previews",
          isOn: Binding(
            get: { manager.preferences.value.privacyModeEnabled },
            set: { manager.preferences.value.privacyModeEnabled = $0 }
          ))
        Picker(
          "Automatically clear private Pocket references",
          selection: Binding(
            get: { manager.preferences.value.privacyAutoClearMinutes },
            set: { manager.preferences.value.privacyAutoClearMinutes = $0 }
          )
        ) {
          Text("Never").tag(0)
          Text("After 15 minutes").tag(15)
          Text("After 1 hour").tag(60)
          Text("After 24 hours").tag(1_440)
        }
        Text(
          "Clearing removes GrorPo’s references and temporary snippets only. Original files are never deleted."
        )
        .foregroundStyle(.secondary)
      }
      Section("Local-first") {
        Label("No analytics, accounts, or network requests", systemImage: "checkmark.shield.fill")
        Label("On-device Vision text recognition", systemImage: "eye.fill")
        Label("Security-scoped file bookmarks", systemImage: "bookmark.fill")
      }
    }
    .formStyle(.grouped)
  }

  private func historySymbol(_ operation: DragHistoryOperation) -> String {
    switch operation {
    case .collect: "shippingbox"
    case .copy: "doc.on.doc"
    case .move: "arrow.right"
    case .transform: "wand.and.stars"
    case .recipe: "square.stack.3d.up.badge.automatic"
    case .park: "pause.circle"
    }
  }

  private func collectionDescription(_ collection: SmartCollection) -> String {
    var details =
      collection.appendToLatestPocket ? "Append to latest Pocket" : "Create a new Pocket"
    if collection.privacyMode { details += " · Private" }
    if collection.autoExpireMinutes > 0 {
      details += " · Auto-clear \(collection.autoExpireMinutes)m"
    }
    return details
  }
}
