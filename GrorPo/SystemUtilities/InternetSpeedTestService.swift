import Combine
import Foundation

enum SpeedTestPhase: Equatable, Sendable {
    case idle
    case latency
    case download
    case upload
    case complete
    case failed

    var title: String {
        switch self {
        case .idle: "Ready"
        case .latency: "Measuring latency…"
        case .download: "Testing download…"
        case .upload: "Testing upload…"
        case .complete: "Test complete"
        case .failed: "Couldn’t complete test"
        }
    }

    var isRunning: Bool { self == .latency || self == .download || self == .upload }
    var progress: Double {
        switch self {
        case .idle: 0
        case .latency: 0.18
        case .download: 0.5
        case .upload: 0.82
        case .complete: 1
        case .failed: 0
        }
    }
}

enum SpeedTestMath {
    static func megabitsPerSecond(bytes: Int, duration: TimeInterval) -> Double? {
        guard bytes >= 0, duration > 0 else { return nil }
        return Double(bytes) * 8 / duration / 1_000_000
    }
}

private enum SpeedTestError: LocalizedError {
    case invalidResponse
    case emptyDownload

    var errorDescription: String? {
        switch self {
        case .invalidResponse: "The test server returned an unexpected response."
        case .emptyDownload: "No test data was received."
        }
    }
}

@MainActor
final class InternetSpeedTestService: ObservableObject {
    @Published private(set) var phase: SpeedTestPhase = .idle
    @Published private(set) var latencyMilliseconds: Double?
    @Published private(set) var downloadMbps: Double?
    @Published private(set) var uploadMbps: Double?
    @Published private(set) var errorMessage: String?
    @Published private(set) var completedAt: Date?

    private var task: Task<Void, Never>?

    func start() {
        guard !phase.isRunning else { return }
        task?.cancel()
        latencyMilliseconds = nil
        downloadMbps = nil
        uploadMbps = nil
        errorMessage = nil
        completedAt = nil
        phase = .latency

        task = Task { [weak self] in
            guard let self else { return }
            do {
                let session = Self.makeSession()
                defer { session.invalidateAndCancel() }

                latencyMilliseconds = try await Self.measureLatency(using: session)
                try Task.checkCancellation()
                phase = .download
                downloadMbps = try await Self.measureDownload(using: session)
                try Task.checkCancellation()
                phase = .upload
                uploadMbps = try await Self.measureUpload(using: session)
                try Task.checkCancellation()
                phase = .complete
                completedAt = .now
            } catch is CancellationError {
                phase = .idle
            } catch {
                phase = .failed
                errorMessage = error.localizedDescription
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        phase = .idle
    }

    private nonisolated static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForRequest = 25
        configuration.timeoutIntervalForResource = 35
        configuration.httpAdditionalHeaders = ["Accept-Encoding": "identity"]
        return URLSession(configuration: configuration)
    }

    private nonisolated static func endpoint(path: String, bytes: Int? = nil) -> URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "speed.cloudflare.com"
        components.path = path
        var items = [URLQueryItem(name: "cache", value: UUID().uuidString)]
        if let bytes { items.append(URLQueryItem(name: "bytes", value: String(bytes))) }
        components.queryItems = items
        return components.url!
    }

    private nonisolated static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw SpeedTestError.invalidResponse
        }
    }

    private nonisolated static func measureLatency(using session: URLSession) async throws -> Double {
        var samples: [Double] = []
        for _ in 0..<3 {
            var request = URLRequest(url: endpoint(path: "/__down", bytes: 0))
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let start = ContinuousClock.now
            let (_, response) = try await session.data(for: request)
            try validate(response)
            samples.append(Self.seconds(start.duration(to: .now)) * 1_000)
        }
        return samples.sorted()[samples.count / 2]
    }

    private nonisolated static func measureDownload(using session: URLSession) async throws -> Double {
        let expectedBytes = 10_000_000
        var request = URLRequest(url: endpoint(path: "/__down", bytes: expectedBytes))
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let start = ContinuousClock.now
        let (data, response) = try await session.data(for: request)
        try validate(response)
        guard !data.isEmpty else { throw SpeedTestError.emptyDownload }
        let duration = Self.seconds(start.duration(to: .now))
        return SpeedTestMath.megabitsPerSecond(bytes: data.count, duration: duration) ?? 0
    }

    private nonisolated static func measureUpload(using session: URLSession) async throws -> Double {
        let payload = Data(repeating: 0xA5, count: 2_000_000)
        var request = URLRequest(url: endpoint(path: "/__up"))
        request.httpMethod = "POST"
        request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        let start = ContinuousClock.now
        let (_, response) = try await session.upload(for: request, from: payload)
        try validate(response)
        let duration = Self.seconds(start.duration(to: .now))
        return SpeedTestMath.megabitsPerSecond(bytes: payload.count, duration: duration) ?? 0
    }

    private nonisolated static func seconds(_ duration: Duration) -> Double {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
