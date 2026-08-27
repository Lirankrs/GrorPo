import Foundation

/// A deliberately provider-neutral boundary for optional cloud uploads.
/// GrorPo ships without credentials or a default upload service.
protocol CloudUploadProvider: Sendable {
    var displayName: String { get }
    func upload(_ items: [ShelfItem]) async throws -> CloudUploadResult
}

struct CloudUploadResult: Sendable, Equatable {
    let remoteURLs: [URL]
}
