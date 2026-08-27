import AppKit
import Darwin
import Foundation

final class FolderMonitor: @unchecked Sendable {
    let configuration: FolderMonitorConfiguration
    var onNewURLs: (@Sendable ([URL]) -> Void)?

    private let queue: DispatchQueue
    private var source: DispatchSourceFileSystemObject?
    private var descriptor: Int32 = -1
    private var knownNames = Set<String>()

    init(configuration: FolderMonitorConfiguration) {
        self.configuration = configuration
        queue = DispatchQueue(label: "com.grorpo.folder-monitor.\(configuration.id.uuidString)", qos: .utility)
    }

    func start() throws {
        guard source == nil else { return }
        let folder = resolvedFolderURL()
        knownNames = contents(of: folder)
        descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { throw CocoaError(.fileReadNoPermission) }

        let source = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: descriptor,
            eventMask: [.write, .extend, .attrib, .rename, .delete],
            queue: queue
        )
        source.setEventHandler { [weak self] in self?.handleEvent(folder: folder) }
        source.setCancelHandler { [weak self] in
            guard let self, descriptor >= 0 else { return }
            close(descriptor)
            descriptor = -1
        }
        self.source = source
        source.resume()
        Log.folderMonitor.info("Monitoring folder \(folder.lastPathComponent, privacy: .public)")
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func handleEvent(folder: URL) {
        let current = contents(of: folder)
        let added = current.subtracting(knownNames)
        knownNames = current
        let urls = added
            .map { folder.appendingPathComponent($0) }
            .filter { FolderRuleEvaluator.matches(url: $0, rules: configuration.rules, using: configuration.ruleOperator) }
        if !urls.isEmpty { onNewURLs?(urls) }
        if source?.data.contains(.delete) == true || source?.data.contains(.rename) == true { stop() }
    }

    private func contents(of folder: URL) -> Set<String> {
        let keys: [URLResourceKey] = [.isHiddenKey]
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        return Set(urls.map(\.lastPathComponent))
    }

    private func resolvedFolderURL() -> URL {
        guard let data = configuration.bookmarkData else { return configuration.folderURL }
        var stale = false
        return (try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI], relativeTo: nil, bookmarkDataIsStale: &stale)) ?? configuration.folderURL
    }
}

@MainActor
final class FolderMonitorCenter {
    private weak var manager: ShelfManager?
    private var monitors: [UUID: FolderMonitor] = [:]

    init(manager: ShelfManager) { self.manager = manager }

    func reload() {
        monitors.values.forEach { $0.stop() }
        monitors.removeAll()
        guard let manager else { return }
        for configuration in manager.folderMonitorConfigurations where configuration.enabled {
            let monitor = FolderMonitor(configuration: configuration)
            monitor.onNewURLs = { [weak self] urls in
                Task { @MainActor in self?.surface(urls: urls, configuration: configuration) }
            }
            do {
                try monitor.start()
                monitors[configuration.id] = monitor
            } catch {
                Log.folderMonitor.error("Could not monitor \(configuration.name, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func surface(urls: [URL], configuration: FolderMonitorConfiguration) {
        guard let manager else { return }
        let items = urls.compactMap { try? FileReferenceService.makeItem(for: $0) }
        guard !items.isEmpty else { return }
        if configuration.appendToLatestShelf, let id = manager.shelves.last?.id {
            manager.addItems(items, to: id)
        } else {
            manager.createShelf(near: NSEvent.mouseLocation, reason: .folderMonitor, items: items)
        }
    }
}
