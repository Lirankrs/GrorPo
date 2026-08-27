@preconcurrency import QuickLookThumbnailing
import AppKit
import Foundation

final class ThumbnailService: @unchecked Sendable {
    static let shared = ThumbnailService()
    private let cache = NSCache<NSString, NSImage>()

    private init() {
        cache.countLimit = 240
        cache.totalCostLimit = 96 * 1_024 * 1_024
    }

    func thumbnail(for item: ShelfItem, size: CGSize) async -> NSImage? {
        guard let url = FileReferenceService.resolve(item).url else { return nil }
        let cacheKey = "\(url.path)-\(Int(size.width))x\(Int(size.height))"
        if let cached = cache.object(forKey: cacheKey as NSString) { return cached }

        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: size,
            scale: NSScreen.main?.backingScaleFactor ?? 2,
            representationTypes: [.thumbnail, .icon]
        )

        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { [weak self] representation, error in
                guard let representation else {
                    if let error { Log.quickLook.debug("Thumbnail unavailable: \(error.localizedDescription, privacy: .public)") }
                    continuation.resume(returning: NSWorkspace.shared.icon(forFile: url.path))
                    return
                }
                let image = representation.nsImage
                self?.cache.setObject(image, forKey: cacheKey as NSString, cost: max(1, Int(size.width * size.height * 4)))
                continuation.resume(returning: image)
            }
        }
    }
}
