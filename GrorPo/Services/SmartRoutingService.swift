import Foundation

enum SmartRoutingService {
  static func defaultDestinations(fileManager: FileManager = .default) -> [DestinationProfile] {
    let home = fileManager.homeDirectoryForCurrentUser
    return [
      DestinationProfile(
        title: "Downloads", folderURL: home.appendingPathComponent("Downloads", isDirectory: true)),
      DestinationProfile(
        title: "Desktop", folderURL: home.appendingPathComponent("Desktop", isDirectory: true)),
      DestinationProfile(
        title: "Documents", folderURL: home.appendingPathComponent("Documents", isDirectory: true)),
    ].filter { fileManager.fileExists(atPath: $0.folderURL.path) }
  }

  static func ranked(
    destinations: [DestinationProfile],
    items: [ShelfItem],
    sourceBundleIdentifier: String?,
    now: Date = .now
  ) -> [DestinationProfile] {
    let types = Set(items.map(\.contentTypeIdentifier))
    return destinations.sorted { lhs, rhs in
      score(lhs, types: types, sourceBundleIdentifier: sourceBundleIdentifier, now: now)
        > score(rhs, types: types, sourceBundleIdentifier: sourceBundleIdentifier, now: now)
    }
  }

  static func best(
    destinations: [DestinationProfile],
    items: [ShelfItem],
    sourceBundleIdentifier: String?,
    now: Date = .now
  ) -> DestinationProfile? {
    ranked(
      destinations: destinations, items: items, sourceBundleIdentifier: sourceBundleIdentifier,
      now: now
    ).first
  }

  private static func score(
    _ destination: DestinationProfile,
    types: Set<String>,
    sourceBundleIdentifier: String?,
    now: Date
  ) -> Double {
    var value = destination.isFavorite ? 40.0 : 0
    value += log2(Double(destination.usageCount) + 1) * 12
    value += Double(types.intersection(destination.contentTypeIdentifiers).count) * 8
    if let sourceBundleIdentifier,
      destination.sourceBundleIdentifiers.contains(sourceBundleIdentifier)
    {
      value += 18
    }
    if let lastUsedAt = destination.lastUsedAt {
      let days = max(0, now.timeIntervalSince(lastUsedAt) / 86_400)
      value += max(0, 24 - days)
    }
    return value
  }
}
