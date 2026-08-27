import AppKit
import SwiftUI

struct ShelfView: View {
    let shelfID: UUID
    @ObservedObject var manager: ShelfManager
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var isHovering = false

    private var shelf: Shelf? { manager.shelf(withID: shelfID) }
    private var isTargeted: Bool { manager.dropTargetedShelfIDs.contains(shelfID) }

    var body: some View {
        pocketBody
    }

    private var pocketBody: some View {
        ZStack {
            if reduceTransparency {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor))
            } else {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(nsColor: .windowBackgroundColor).opacity(0.05 + manager.preferences.value.materialIntensity * 0.13))
            }

            VStack(spacing: 6) {
                header
                if let shelf, shelf.items.isEmpty { emptyState }
                else if let shelf { content(for: shelf) }
                if let receipt = manager.operationReceipts[shelfID] { receiptView(receipt) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(accentColor.opacity(isTargeted ? 0.88 : 0.32), lineWidth: isTargeted ? 2 : 0.8)
        }
        .scaleEffect(isTargeted && !reduceMotion ? 1.025 : 1)
        .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.82), value: isTargeted)
        .onHover { isHovering = $0 }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("GrorPo Pocket")
    }

    private var header: some View {
        HStack(spacing: 5) {
            ZStack(alignment: .leading) {
                ShelfWindowDragHandleRepresentable()
                HStack(spacing: 5) {
                    Circle()
                        .fill(accentColor)
                        .frame(width: 7, height: 7)
                        .accessibilityHidden(true)

                    Text(manager.isPrivacyEnabled(for: shelfID) ? "Private Pocket" : (shelf?.displayTitle ?? "Pocket"))
                        .font(.system(.caption, design: .rounded, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .allowsHitTesting(false)
            }
            .frame(maxWidth: .infinity, minHeight: 20, alignment: .leading)
            .help("Drag the title to move this Pocket")

            Button {
                manager.togglePin(shelfID)
            } label: {
                Image(systemName: shelf?.isPinned == true ? "pin.fill" : "pin")
                    .symbolRenderingMode(.hierarchical)
            }
            .buttonStyle(.plain)
            .help(shelf?.isPinned == true ? "Unpin Pocket" : "Pin Pocket")
            .accessibilityLabel(shelf?.isPinned == true ? "Unpin Pocket" : "Pin Pocket")

            Menu {
                Button("Quick Look", systemImage: "eye") { manager.previewShelf(shelfID) }
                Button("Show Details", systemImage: "list.bullet.rectangle") {
                    manager.showDetails(for: shelfID)
                }
                Button("Reveal in Finder", systemImage: "folder") {
                    if let shelf { manager.fileActions.reveal(shelf.items) }
                }
                .disabled(shelf?.items.isEmpty != false)
                Button("Save as ZIP…", systemImage: "archivebox") {
                    manager.saveShelfAsZip(shelfID)
                }
                .disabled(shelf?.items.isEmpty != false)
                Divider()
                Menu("Accent") {
                    ForEach(ShelfAccent.allCases) { accent in
                        Button(accent.title) { manager.setAccent(shelfID, accent: accent) }
                    }
                }
                Menu("Dock") {
                    Button("Left") { manager.dock(shelfID, edge: .left) }
                    Button("Right") { manager.dock(shelfID, edge: .right) }
                    Button("Undock") { manager.dock(shelfID, edge: nil) }
                }
                Button("Continue Later", systemImage: "pause.circle") { manager.parkShelf(shelfID) }
                Button(
                    shelf?.isPrivate == true ? "Show Pocket Contents" : "Hide Pocket Contents",
                    systemImage: shelf?.isPrivate == true ? "eye" : "eye.slash"
                ) { manager.togglePrivacy(for: shelfID) }
                Button("Open Pocket Library", systemImage: "rectangle.stack") { manager.showOrbitLibrary() }
                Divider()
                Button("Clear Pocket", systemImage: "trash", role: .destructive) { manager.clearShelf(shelfID) }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Pocket Actions")

            Button {
                manager.closeShelf(shelfID)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Close Pocket")
            .accessibilityLabel("Close Pocket")
        }
        .foregroundStyle(.primary)
        .opacity(isHovering ? 1 : 0.86)
    }

    private var emptyState: some View {
        VStack(spacing: 5) {
            Image(systemName: isTargeted ? "shippingbox.and.arrow.backward.fill" : "shippingbox")
                .font(.system(size: 29, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(accentColor)
                .contentTransition(.symbolEffect(.replace))
            Text(isTargeted ? "Release into Pocket" : "Drop into Pocket")
                .font(.system(.body, design: .rounded, weight: .semibold))
            Text("Files stay exactly where they are")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Empty Pocket. Drop files here. Files stay in their original locations.")
    }

    private func content(for shelf: Shelf) -> some View {
        VStack(spacing: 3) {
            ZStack {
                ShelfThumbnailStack(
                    items: shelf.items,
                    accent: accentColor,
                    obscured: manager.isPrivacyEnabled(for: shelfID),
                    thumbnailSize: manager.preferences.value.thumbnailSize
                )
                ShelfDragSourceRepresentable(shelfID: shelfID, items: shelf.items, manager: manager)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Drag \(shelf.items.count) items")
            }
            .contentShape(Rectangle())

            HStack(spacing: 6) {
                Text(manager.isPrivacyEnabled(for: shelfID)
                     ? "Contents hidden"
                     : (shelf.items.count == 1 ? shelf.items[0].displayName : "\(shelf.items.count) items"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 2)
                Button("Choose Items", systemImage: "checklist") {
                    manager.showDetails(for: shelfID)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Choose files to drag out or remove from this Pocket")
                Button("Reveal in Finder", systemImage: "folder") {
                    manager.fileActions.reveal(shelf.items)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Reveal the original items in Finder")
                Button("ZIP…", systemImage: "archivebox") {
                    manager.saveShelfAsZip(shelfID)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Create a ZIP archive and choose where to save it")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .contain)
    }

    private func receiptView(_ receipt: OperationReceipt) -> some View {
        HStack(spacing: 5) {
            Image(systemName: receipt.tone == .failure ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(receipt.tone == .failure ? .orange : .green)
            VStack(alignment: .leading, spacing: 1) {
                Text(receipt.title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                if receipt.tone != .success {
                    Text(receipt.detail)
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 2)
            if let historyID = receipt.historyEntryID {
                Button("Undo") { manager.undoHistoryEntry(historyID) }
                    .buttonStyle(.plain)
                    .font(.caption2.weight(.semibold))
            }
            Button("Dismiss", systemImage: "xmark") { manager.dismissReceipt(for: shelfID) }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.86), in: Capsule())
        .help(receipt.detail)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(receipt.title). \(receipt.detail)")
    }

    private var accentColor: Color {
        switch shelf?.accentStyle ?? .neutral {
        case .neutral: Color(nsColor: .secondaryLabelColor)
        case .blue: Color(nsColor: .systemBlue)
        case .purple: Color(nsColor: .systemPurple)
        case .pink: Color(nsColor: .systemPink)
        case .orange: Color(nsColor: .systemOrange)
        case .green: Color(nsColor: .systemGreen)
        }
    }
}

private struct ShelfThumbnailStack: View {
    let items: [ShelfItem]
    let accent: Color
    let obscured: Bool
    let thumbnailSize: Double

    var body: some View {
        ZStack {
            ForEach(Array(items.prefix(4).enumerated()).reversed(), id: \.element.id) { index, item in
                ShelfThumbnailView(item: item, obscured: obscured)
                    .frame(width: thumbnailSize, height: thumbnailSize * 0.9)
                    .rotationEffect(.degrees(Double(index - 1) * 3.2))
                    .offset(x: CGFloat(index - 1) * 8, y: CGFloat(index) * -2)
                    .shadow(color: .black.opacity(0.16), radius: 5, y: 3)
            }
            if items.count > 4 {
                Text("+\(items.count - 4)")
                    .font(.caption2.bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.regularMaterial, in: Capsule())
                    .offset(x: 45, y: 25)
            }
        }
    }
}

private struct ShelfThumbnailView: View {
    let item: ShelfItem
    let obscured: Bool
    @State private var image: NSImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
            if obscured {
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            } else if let image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .padding(5)
            } else if item.availability == .missing {
                Image(systemName: "questionmark.folder")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(.white.opacity(0.32), lineWidth: 0.7)
        }
        .task(id: item.id) {
            image = await ThumbnailService.shared.thumbnail(for: item, size: CGSize(width: 128, height: 128))
        }
        .accessibilityLabel(obscured ? "Private item" : item.displayName)
    }
}
