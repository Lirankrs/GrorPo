import AppKit
import Foundation
@preconcurrency import ImageIO
import UniformTypeIdentifiers
import Vision

enum FileActionError: LocalizedError {
  case noItems
  case unsupportedImage
  case processFailed(String)

  var errorDescription: String? {
    switch self {
    case .noItems: "No available items were selected."
    case .unsupportedImage: "The selected image format could not be processed."
    case .processFailed(let output): output
    }
  }
}

struct RecognizedSensitiveRegion: Sendable {
  let kind: SensitiveDataKind
  let normalizedBoundingBox: CGRect
}

struct ScreenshotOCRResult: Sendable {
  let text: String
  let sensitiveRegions: [RecognizedSensitiveRegion]
}

@MainActor
final class FileActionService {
  private var sharingPicker: NSSharingServicePicker?
  func reveal(_ items: [ShelfItem]) {
    let urls = items.compactMap { FileReferenceService.resolve($0).url }
    guard !urls.isEmpty else {
      NSSound.beep()
      return
    }
    NSWorkspace.shared.activateFileViewerSelecting(urls)
  }

  func copyPaths(_ items: [ShelfItem]) {
    let paths = items.compactMap { FileReferenceService.resolve($0).url?.path }
    guard !paths.isEmpty else {
      NSSound.beep()
      return
    }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(paths.joined(separator: "\n"), forType: .string)
  }

  func moveToTrash(_ items: [ShelfItem], completion: @escaping @MainActor (Error?) -> Void) {
    let urls = items.compactMap { FileReferenceService.resolve($0).url }
    guard !urls.isEmpty else {
      completion(FileActionError.noItems)
      return
    }
    NSWorkspace.shared.recycle(urls) { _, error in
      Task { @MainActor in completion(error) }
    }
  }

  func share(_ items: [ShelfItem]) {
    let urls = items.compactMap { FileReferenceService.resolve($0).url }
    guard !urls.isEmpty, let view = NSApp.keyWindow?.contentView ?? NSApp.windows.first?.contentView
    else {
      NSSound.beep()
      return
    }
    let picker = NSSharingServicePicker(items: urls)
    sharingPicker = picker
    let anchor = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
    picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
  }

  func createZip(from items: [ShelfItem], destinationDirectory: URL? = nil) async throws -> URL {
    let urls = items.compactMap { FileReferenceService.resolve($0).url }
    guard !urls.isEmpty else { throw FileActionError.noItems }
    let directory = destinationDirectory ?? urls[0].deletingLastPathComponent()
    let baseName =
      items.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : "GrorPo Items"
    let output = FilenameUtilities.uniqueURL(in: directory, desiredName: "\(baseName).zip")

    return try await createZip(from: items, to: output)
  }

  func createZip(from items: [ShelfItem], to destinationURL: URL) async throws -> URL {
    let urls = items.compactMap { FileReferenceService.resolve($0).url }
    guard !urls.isEmpty else { throw FileActionError.noItems }
    let output = destinationURL.standardizedFileURL
    guard !urls.contains(where: { $0.standardizedFileURL == output }) else {
      throw FileActionError.processFailed("Choose a ZIP name that does not replace a source item.")
    }
    if FileManager.default.fileExists(atPath: output.path) {
      try FileManager.default.removeItem(at: output)
    }

    if urls.count == 1 {
      try await runProcess(
        executable: URL(fileURLWithPath: "/usr/bin/ditto"),
        arguments: ["-c", "-k", "--sequesterRsrc", "--keepParent", urls[0].path, output.path]
      )
    } else {
      let commonParent = urls[0].deletingLastPathComponent()
      let sameParent = urls.allSatisfy { $0.deletingLastPathComponent() == commonParent }
      let arguments =
        ["-r", "-q", output.path] + (sameParent ? urls.map(\.lastPathComponent) : urls.map(\.path))
      try await runProcess(
        executable: URL(fileURLWithPath: "/usr/bin/zip"),
        arguments: arguments,
        currentDirectory: sameParent ? commonParent : nil
      )
    }
    return output
  }

  func resizeImage(
    item: ShelfItem,
    maximumPixelSize: Int,
    destinationDirectory: URL? = nil,
    outputType: UTType = .png,
    quality: Double = 0.9
  ) async throws -> URL {
    guard let sourceURL = FileReferenceService.resolve(item).url else {
      throw FileActionError.noItems
    }
    let directory = destinationDirectory ?? sourceURL.deletingLastPathComponent()
    let ext = outputType.preferredFilenameExtension ?? "png"
    let output = FilenameUtilities.uniqueURL(
      in: directory,
      desiredName:
        "\(sourceURL.deletingPathExtension().lastPathComponent)-\(maximumPixelSize).\(ext)"
    )

    return try await Task.detached(priority: .userInitiated) {
      guard let source = CGImageSourceCreateWithURL(sourceURL as CFURL, nil),
        let image = CGImageSourceCreateThumbnailAtIndex(
          source, 0,
          [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maximumPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
          ] as CFDictionary),
        let destination = CGImageDestinationCreateWithURL(
          output as CFURL, outputType.identifier as CFString, 1, nil)
      else {
        throw FileActionError.unsupportedImage
      }
      CGImageDestinationAddImage(
        destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
      guard CGImageDestinationFinalize(destination) else { throw FileActionError.unsupportedImage }
      return output
    }.value
  }

  func convertImage(item: ShelfItem, outputType: UTType, quality: Double = 0.88) async throws -> URL
  {
    try await resizeImage(
      item: item,
      maximumPixelSize: 16_384,
      outputType: outputType,
      quality: quality
    )
  }

  func copy(_ items: [ShelfItem], to destinationDirectory: URL) async throws -> [URL] {
    let sourceURLs = items.compactMap { FileReferenceService.resolve($0).url }
    guard !sourceURLs.isEmpty else { throw FileActionError.noItems }
    return try await Task.detached(priority: .userInitiated) {
      try FileManager.default.createDirectory(
        at: destinationDirectory, withIntermediateDirectories: true)
      var outputs: [URL] = []
      do {
        for source in sourceURLs {
          let destination = FilenameUtilities.uniqueURL(
            in: destinationDirectory, desiredName: source.lastPathComponent)
          try FileManager.default.copyItem(at: source, to: destination)
          outputs.append(destination)
        }
        return outputs
      } catch {
        for output in outputs { try? FileManager.default.removeItem(at: output) }
        throw error
      }
    }.value
  }

    func move(_ items: [ShelfItem], to destinationDirectory: URL) async throws -> [URL] {
    let sourceURLs = items.compactMap { FileReferenceService.resolve($0).url }
    guard !sourceURLs.isEmpty else { throw FileActionError.noItems }
    return try await Task.detached(priority: .userInitiated) {
      try FileManager.default.createDirectory(
        at: destinationDirectory, withIntermediateDirectories: true)
      var movedPairs: [(source: URL, destination: URL)] = []
      do {
        for source in sourceURLs {
          let destination = FilenameUtilities.uniqueURL(
            in: destinationDirectory, desiredName: source.lastPathComponent)
          try FileManager.default.moveItem(at: source, to: destination)
          movedPairs.append((source, destination))
        }
        return movedPairs.map(\.destination)
      } catch {
        for pair in movedPairs.reversed()
        where !FileManager.default.fileExists(atPath: pair.source.path) {
          try? FileManager.default.moveItem(at: pair.destination, to: pair.source)
        }
        throw error
      }
        }.value
    }

    func rename(_ item: ShelfItem, to requestedName: String) async throws -> URL {
        guard let sourceURL = FileReferenceService.resolve(item).url else { throw FileActionError.noItems }
        let sanitizedName = FilenameUtilities.sanitized(requestedName)
        guard sanitizedName != sourceURL.lastPathComponent else { return sourceURL }
        let destination = FilenameUtilities.uniqueURL(
            in: sourceURL.deletingLastPathComponent(),
            desiredName: sanitizedName
        )
        return try await Task.detached(priority: .userInitiated) {
            try FileManager.default.moveItem(at: sourceURL, to: destination)
            return destination
        }.value
    }

  func createRenamedCopies(from items: [ShelfItem], template: String) async throws -> [URL] {
    let sourceURLs = items.compactMap { FileReferenceService.resolve($0).url }
    guard !sourceURLs.isEmpty else { throw FileActionError.noItems }
    return try await Task.detached(priority: .userInitiated) {
      var outputs: [URL] = []
      do {
        for (offset, source) in sourceURLs.enumerated() {
          let stem = source.deletingPathExtension().lastPathComponent
          let ext = source.pathExtension
          var desired =
            template
            .replacingOccurrences(of: "{name}", with: stem)
            .replacingOccurrences(of: "{index}", with: String(offset + 1))
            .replacingOccurrences(of: "{ext}", with: ext)
          if source.hasDirectoryPath { desired = desired.replacingOccurrences(of: ".", with: "-") }
          let output = FilenameUtilities.uniqueURL(
            in: source.deletingLastPathComponent(), desiredName: desired)
          try FileManager.default.copyItem(at: source, to: output)
          outputs.append(output)
        }
        return outputs
      } catch {
        for output in outputs { try? FileManager.default.removeItem(at: output) }
        throw error
      }
    }.value
  }

  func extractText(from item: ShelfItem) async throws -> String {
    try await recognizeScreenshotText(from: item).text
  }

  func recognizeScreenshotText(from item: ShelfItem) async throws -> ScreenshotOCRResult {
    guard let url = FileReferenceService.resolve(item).url else { throw FileActionError.noItems }
    return try await Task.detached(priority: .userInitiated) {
      guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
        let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
      else { throw FileActionError.unsupportedImage }
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.usesLanguageCorrection = true
      request.automaticallyDetectsLanguage = true
      try VNImageRequestHandler(cgImage: image).perform([request])
      var lines: [String] = []
      var sensitiveRegions: [RecognizedSensitiveRegion] = []
      for observation in request.results ?? [] {
        guard let candidate = observation.topCandidates(1).first else { continue }
        lines.append(candidate.string)
        for finding in PrivacyShield.findings(in: candidate.string, includeAddresses: true) {
          guard let stringRange = Range(finding.span.nsRange, in: candidate.string),
                let box = try? candidate.boundingBox(for: stringRange) else { continue }
          sensitiveRegions.append(RecognizedSensitiveRegion(
            kind: finding.kind,
            normalizedBoundingBox: box.boundingBox
          ))
        }
      }
      return ScreenshotOCRResult(
        text: lines.joined(separator: "\n"),
        sensitiveRegions: sensitiveRegions
      )
    }.value
  }

  private func runProcess(executable: URL, arguments: [String], currentDirectory: URL? = nil)
    async throws
  {
    try await withCheckedThrowingContinuation { continuation in
      let process = Process()
      let errorPipe = Pipe()
      process.executableURL = executable
      process.arguments = arguments
      process.currentDirectoryURL = currentDirectory
      process.standardError = errorPipe
      process.terminationHandler = { process in
        let data = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(data: data, encoding: .utf8) ?? "The operation failed."
        if process.terminationStatus == 0 {
          continuation.resume()
        } else {
          continuation.resume(throwing: FileActionError.processFailed(errorText))
        }
      }
      do { try process.run() } catch { continuation.resume(throwing: error) }
    }
  }
}
