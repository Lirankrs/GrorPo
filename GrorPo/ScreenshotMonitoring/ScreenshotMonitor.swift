import AppKit
import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ScreenshotMonitor {
    private weak var manager: ShelfManager?
    private let preferences: PreferencesStore
    private var monitor: FolderMonitor?
    private var cancellable: AnyCancellable?
    private var latestShelfID: UUID?

    init(manager: ShelfManager, preferences: PreferencesStore) {
        self.manager = manager
        self.preferences = preferences
        cancellable = preferences.$value
            .removeDuplicates()
            .sink { [weak self] _ in self?.reload() }
    }

    func reload() {
        monitor?.stop()
        monitor = nil
        guard preferences.value.screenshotShelfEnabled || preferences.value.screenshotTextNoteEnabled else { return }
        let directory = preferences.value.screenshotDirectory ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop")
        var configuration = FolderMonitorConfiguration(name: "Screenshots", folderURL: directory)
        configuration.rules = [
            FolderRule(field: .fileExtension, comparison: .equals, value: "png"),
            FolderRule(field: .fileExtension, comparison: .equals, value: "jpg"),
            FolderRule(field: .fileExtension, comparison: .equals, value: "heic")
        ]
        let monitor = FolderMonitor(configuration: configuration)
        monitor.onNewURLs = { [weak self] urls in
            let screenshots = urls.filter { Self.looksLikeScreenshot($0) }
            guard !screenshots.isEmpty else { return }
            Task { @MainActor in self?.surface(screenshots) }
        }
        do { try monitor.start(); self.monitor = monitor }
        catch { Log.folderMonitor.error("Screenshot monitor failed: \(error.localizedDescription, privacy: .public)") }
    }

    private func surface(_ urls: [URL]) {
        guard let manager else { return }
        if preferences.value.screenshotShelfEnabled {
            let items = urls.compactMap { try? FileReferenceService.makeItem(for: $0) }
            if !items.isEmpty {
                if preferences.value.appendScreenshots,
                   let latestShelfID,
                   manager.shelf(withID: latestShelfID) != nil {
                    manager.addItems(items, to: latestShelfID)
                } else {
                    latestShelfID = manager.createShelf(reason: .screenshot, items: items)
                }
            }
            if preferences.value.copyScreenshotToClipboard, let lastURL = urls.last,
               let image = NSImage(contentsOf: lastURL) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.writeObjects([image])
            }
        }

        if preferences.value.screenshotTextNoteEnabled {
            for url in urls {
                Task { @MainActor [weak manager] in
                    await manager?.openScreenshotTextNoteIfPresent(for: url)
                }
            }
        }
    }

    nonisolated static func looksLikeScreenshot(_ url: URL) -> Bool {
        let name = url.deletingPathExtension().lastPathComponent.lowercased()
        return name.contains("screen shot") || name.contains("screenshot") || name.contains("צילום מסך")
    }
}
