import AppKit
import Foundation
import UniformTypeIdentifiers

struct WorkflowExecutionResult: Sendable {
  var items: [ShelfItem]
  var outputURLs: [URL]
  var summary: String
}

@MainActor
final class WorkflowEngine {
  private let fileActions: FileActionService

  init(fileActions: FileActionService) {
    self.fileActions = fileActions
  }

  func run(_ recipe: WorkflowRecipe, items originalItems: [ShelfItem]) async throws
    -> WorkflowExecutionResult
  {
    guard !originalItems.isEmpty else { throw FileActionError.noItems }
    var workingItems = originalItems
    var outputs: [URL] = []

    do {
      for step in recipe.steps {
        switch step.kind {
        case .resizeImages:
          let maximum = Int(step.parameters["maximumPixelSize"] ?? "1920") ?? 1920
          let images = workingItems.filter { $0.contentType.conforms(to: .image) }
          guard !images.isEmpty else { continue }
          var resized: [URL] = []
          for image in images {
            resized.append(
              try await fileActions.resizeImage(item: image, maximumPixelSize: maximum))
          }
          outputs.append(contentsOf: resized)
          workingItems = resized.compactMap { try? FileReferenceService.makeItem(for: $0) }

        case .convertImages:
          let type = UTType(step.parameters["type"] ?? UTType.jpeg.identifier) ?? .jpeg
          let quality = Double(step.parameters["quality"] ?? "0.88") ?? 0.88
          let images = workingItems.filter { $0.contentType.conforms(to: .image) }
          guard !images.isEmpty else { continue }
          var converted: [URL] = []
          for image in images {
            converted.append(
              try await fileActions.convertImage(item: image, outputType: type, quality: quality))
          }
          outputs.append(contentsOf: converted)
          workingItems = converted.compactMap { try? FileReferenceService.makeItem(for: $0) }

        case .renameCopies:
          let template = step.parameters["template"] ?? "{name} {index}.{ext}"
          let renamed = try await fileActions.createRenamedCopies(
            from: workingItems, template: template)
          outputs.append(contentsOf: renamed)
          workingItems = renamed.compactMap { try? FileReferenceService.makeItem(for: $0) }

        case .createZip:
          let output = try await fileActions.createZip(from: workingItems)
          outputs.append(output)
          workingItems = [try FileReferenceService.makeItem(for: output)]

        case .copyTo:
          guard let path = step.parameters["destinationPath"] else {
            throw FileActionError.processFailed("The recipe is missing its destination.")
          }
          let copied = try await fileActions.copy(
            workingItems, to: URL(fileURLWithPath: path, isDirectory: true))
          outputs.append(contentsOf: copied)
          workingItems = copied.compactMap { try? FileReferenceService.makeItem(for: $0) }

        case .moveTo:
          guard let path = step.parameters["destinationPath"] else {
            throw FileActionError.processFailed("The recipe is missing its destination.")
          }
          let moved = try await fileActions.move(
            workingItems, to: URL(fileURLWithPath: path, isDirectory: true))
          outputs.append(contentsOf: moved)
          workingItems = moved.compactMap { try? FileReferenceService.makeItem(for: $0) }

        case .extractText:
          let images = workingItems.filter { $0.contentType.conforms(to: .image) }
          guard !images.isEmpty else { throw FileActionError.unsupportedImage }
          var recognizedText: [String] = []
          for image in images {
            let text = try await fileActions.extractText(from: image)
            if !text.isEmpty { recognizedText.append(text) }
          }
          let text = recognizedText.joined(separator: "\n\n")
          NSPasteboard.general.clearContents()
          NSPasteboard.general.setString(text, forType: .string)
        }
      }
    } catch {
      if !recipe.steps.contains(where: { $0.kind == .moveTo }) {
        let partialOutputs = outputs
        await Task.detached(priority: .utility) {
          for output in partialOutputs where FileManager.default.fileExists(atPath: output.path) {
            try? FileManager.default.removeItem(at: output)
          }
        }.value
      }
      throw error
    }

    return WorkflowExecutionResult(
      items: workingItems,
      outputURLs: Array(Set(outputs.map(\.standardizedFileURL))),
      summary:
        "Ran \(recipe.name) on \(originalItems.count) item\(originalItems.count == 1 ? "" : "s")"
    )
  }
}
