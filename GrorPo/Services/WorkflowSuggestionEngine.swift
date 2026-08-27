import Foundation

enum WorkflowSuggestionEngine {
  static func suggestions(
    from history: [DragHistoryEntry],
    existingFingerprints: Set<String>
  ) -> [AutomationSuggestion] {
    let recentRoutes =
      history
      .filter { $0.operation == .copy && $0.undoneAt == nil && $0.destinationURL != nil }
      .prefix(60)

    let groups = Dictionary(grouping: recentRoutes) { entry -> String in
      let destination = entry.destinationURL?.standardizedFileURL.path ?? ""
      let type = entry.contentTypeIdentifiers.first ?? "public.data"
      let source = entry.sourceBundleIdentifier ?? "any-app"
      return "\(destination)|\(type)|\(source)"
    }

    return groups.compactMap { fingerprint, entries in
      guard entries.count >= 3,
        !existingFingerprints.contains(fingerprint),
        let destination = entries.first?.destinationURL
      else { return nil }
      let typeDescription = entries.first?.contentTypeIdentifiers.first ?? "matching files"
      let destinationName = destination.lastPathComponent
      let recipe = WorkflowRecipe(
        name: "Route to \(destinationName)",
        detail: "Copy matching items to \(destinationName)",
        symbolName: "arrow.triangle.branch",
        steps: [WorkflowStep(kind: .copyTo, parameters: ["destinationPath": destination.path])]
      )
      return AutomationSuggestion(
        title: "Make this route automatic?",
        reason: "You routed \(typeDescription) to \(destinationName) \(entries.count) times.",
        fingerprint: fingerprint,
        proposedRecipe: recipe
      )
    }
    .sorted { $0.createdAt > $1.createdAt }
  }
}
