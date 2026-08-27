import AppKit
import SwiftUI

@MainActor
final class ShelfDetailWindowController: NSWindowController {
    init(shelfID: UUID, manager: ShelfManager) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 620, height: 410),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Pocket Contents"
        window.toolbarStyle = .unified
        window.contentView = NSHostingView(rootView: ShelfDetailView(shelfID: shelfID, manager: manager))
        window.center()
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }
}

private struct ShelfDetailView: View {
    let shelfID: UUID
    @ObservedObject var manager: ShelfManager
    @State private var selection = Set<UUID>()
    @State private var gridMode = false

    private var shelf: Shelf? { manager.shelf(withID: shelfID) }

    var body: some View {
        VStack(spacing: 0) {
            if let shelf, !shelf.items.isEmpty {
                Group {
                    if gridMode {
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 120), spacing: 12)], spacing: 12) {
                                ForEach(shelf.items) { item in detailCard(item) }
                            }
                            .padding()
                        }
                    } else {
                        List(shelf.items) { item in
                            HStack(spacing: 10) {
                                Image(systemName: selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                                    .font(.system(size: 17, weight: .medium))
                                    .foregroundStyle(selection.contains(item.id) ? Color.accentColor : Color.secondary)
                                    .accessibilityHidden(true)
                                DetailThumbnail(item: item)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.displayName).lineLimit(1).truncationMode(.middle)
                                    Text(detailText(for: item)).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture { toggleSelection(item.id) }
                            .contextMenu { contextMenu(for: item) }
                            .accessibilityAddTraits(selection.contains(item.id) ? .isSelected : [])
                        }
                    }
                }
                Divider()
                selectionBar(items: shelf.items)
            } else {
                ContentUnavailableView("Empty Pocket", systemImage: "shippingbox", description: Text("Drop items onto the floating Pocket to hold them here."))
            }
        }
        .toolbar {
            ToolbarItemGroup {
                Button("Quick Look", systemImage: "eye") { previewSelection() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Reveal", systemImage: "folder") { revealSelection() }
                Picker("Layout", selection: $gridMode) {
                    Image(systemName: "list.bullet").tag(false)
                    Image(systemName: "square.grid.2x2").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 75)
            }
        }
        .onChange(of: shelf?.items.map(\.id) ?? []) { _, currentIDs in
            selection.formIntersection(Set(currentIDs))
        }
    }

    private func detailCard(_ item: ShelfItem) -> some View {
        VStack(spacing: 7) {
            DetailThumbnail(item: item).frame(width: 82, height: 82)
            Text(item.displayName).font(.caption).lineLimit(2).multilineTextAlignment(.center)
        }
        .padding(10)
        .frame(maxWidth: .infinity)
        .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
        .overlay(alignment: .topTrailing) {
            Image(systemName: selection.contains(item.id) ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(selection.contains(item.id) ? Color.accentColor : Color.secondary)
                .padding(7)
        }
        .contentShape(Rectangle())
        .onTapGesture { toggleSelection(item.id) }
        .contextMenu { contextMenu(for: item) }
        .accessibilityAddTraits(selection.contains(item.id) ? .isSelected : [])
    }

    private func selectionBar(items: [ShelfItem]) -> some View {
        HStack(spacing: 10) {
            Text(selection.isEmpty ? "Click files to select them" : "\(selection.count) selected")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button(selection.count == items.count ? "Clear Selection" : "Select All") {
                if selection.count == items.count { selection.removeAll() }
                else { selection = Set(items.map(\.id)) }
            }
            .controlSize(.small)

            if !selection.isEmpty {
                dragSelectedControl(items: items)
                Button("Remove from Pocket", systemImage: "minus.circle") {
                    let selectedIDs = selection
                    selection.removeAll()
                    manager.removeItems(selectedIDs, from: shelfID)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Remove the selected references. Original files stay where they are.")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func dragSelectedControl(items: [ShelfItem]) -> some View {
        let selected = items.filter { selection.contains($0.id) }
        return ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 0.7)
            Label("Drag Out", systemImage: "arrow.up.right.square")
                .font(.caption.weight(.medium))
                .allowsHitTesting(false)
            ShelfDragSourceRepresentable(
                shelfID: shelfID,
                items: selected,
                manager: manager,
                closesShelfOnSuccess: false,
                previewsOnDoubleClick: false,
                dragToolTip: "Drag the selected files out of this Pocket"
            )
            .accessibilityLabel("Drag \(selected.count) selected files out")
        }
        .frame(width: 92, height: 26)
        .help("Drag this control to Finder or another app")
    }

    @ViewBuilder
    private func contextMenu(for item: ShelfItem) -> some View {
        Button("Quick Look") { manager.quickLook.present(items: [item]) }
        Button("Reveal in Finder") { manager.fileActions.reveal([item]) }
        Button("Copy Path") { manager.fileActions.copyPaths([item]) }
        Button("Rename…") { manager.promptToRenameItem(item.id, in: shelfID) }
        Divider()
        Button("Remove from Pocket", role: .destructive) { manager.removeItem(item.id, from: shelfID) }
        Button("Move File to Trash", role: .destructive) { manager.moveItemToTrash(item.id, from: shelfID) }
    }

    private func selectedItems() -> [ShelfItem] {
        guard let shelf else { return [] }
        return selection.isEmpty ? shelf.items : shelf.items.filter { selection.contains($0.id) }
    }

    private func toggleSelection(_ itemID: UUID) {
        if selection.contains(itemID) { selection.remove(itemID) }
        else { selection.insert(itemID) }
    }

    private func previewSelection() { manager.quickLook.present(items: selectedItems()) }
    private func revealSelection() { manager.fileActions.reveal(selectedItems()) }

    private func detailText(for item: ShelfItem) -> String {
        if item.availability != .available { return "File unavailable" }
        let type = item.contentType.localizedDescription ?? item.contentTypeIdentifier
        guard let bytes = item.fileSize else { return type }
        return "\(type) · \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file))"
    }
}

private struct DetailThumbnail: View {
    let item: ShelfItem
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().aspectRatio(contentMode: .fit) }
            else { ProgressView().controlSize(.small) }
        }
        .frame(width: 42, height: 42)
        .task(id: item.id) { image = await ThumbnailService.shared.thumbnail(for: item, size: CGSize(width: 160, height: 160)) }
        .accessibilityLabel(item.displayName)
    }
}
