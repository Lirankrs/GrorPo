import AppKit
import Foundation

@MainActor
final class SmartCollectionMonitorCenter {
  private weak var manager: ShelfManager?
  private var monitors: [UUID: FolderMonitor] = [:]

  init(manager: ShelfManager) { self.manager = manager }

  func reload() {
    monitors.values.forEach { $0.stop() }
    monitors.removeAll()
    guard let manager else { return }

    for collection in manager.smartCollections where collection.enabled {
      guard let folder = resolvedFolder(for: collection) else { continue }
      let configuration = FolderMonitorConfiguration(
        id: collection.id,
        name: collection.name,
        folderURL: folder,
        bookmarkData: collection.bookmarkData,
        enabled: true,
        appendToLatestShelf: collection.appendToLatestPocket,
        ruleOperator: .or,
        rules: collection.rules
      )
      let monitor = FolderMonitor(configuration: configuration)
      monitor.onNewURLs = { [weak self] urls in
        Task { @MainActor in self?.surface(urls, into: collection) }
      }
      do {
        try monitor.start()
        monitors[collection.id] = monitor
      } catch {
        Log.folderMonitor.error(
          "Smart Collection \(collection.name, privacy: .public) failed: \(error.localizedDescription, privacy: .public)"
        )
      }
    }
  }

  private func resolvedFolder(for collection: SmartCollection) -> URL? {
    switch collection.source {
    case .downloads:
      FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        "Downloads", isDirectory: true)
    case .screenshots:
      AppEnvironment.shared.preferences.value.screenshotDirectory
        ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
          "Desktop", isDirectory: true)
    case .customFolder:
      collection.folderURL
    }
  }

  private func surface(_ urls: [URL], into collection: SmartCollection) {
    guard let manager else { return }
    let filtered =
      collection.source == .screenshots ? urls.filter(ScreenshotMonitor.looksLikeScreenshot) : urls
    let items = filtered.compactMap { try? FileReferenceService.makeItem(for: $0) }
    guard !items.isEmpty else { return }
    manager.collect(items, using: collection)
  }
}
