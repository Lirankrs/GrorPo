import Foundation

struct ScriptExecutionResult: Equatable, Sendable {
    var standardOutput: String
    var standardError: String
    var exitCode: Int32
}

enum ScriptRunnerError: LocalizedError {
    case notExecutable(URL)
    case failed(ScriptExecutionResult)

    var errorDescription: String? {
        switch self {
        case .notExecutable(let url): "The script is not executable: \(url.lastPathComponent)"
        case .failed(let result): result.standardError.isEmpty ? "The script exited with code \(result.exitCode)." : result.standardError
        }
    }
}

final class ScriptRunner: @unchecked Sendable {
    func run(executable: URL, arguments: [String], items: [ShelfItem]) async throws -> ScriptExecutionResult {
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw ScriptRunnerError.notExecutable(executable)
        }
        let paths = items.compactMap { FileReferenceService.resolve($0).url?.path }
        let process = Process()
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.executableURL = executable
        // Every value is a separate argv entry. No shell parses user input.
        process.arguments = arguments + paths
        process.standardOutput = outputPipe
        process.standardError = errorPipe

        return try await withCheckedThrowingContinuation { continuation in
            process.terminationHandler = { process in
                let stdout = String(data: outputPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let stderr = String(data: errorPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                let result = ScriptExecutionResult(standardOutput: stdout, standardError: stderr, exitCode: process.terminationStatus)
                if process.terminationStatus == 0 { continuation.resume(returning: result) }
                else { continuation.resume(throwing: ScriptRunnerError.failed(result)) }
            }
            do { try process.run() }
            catch { continuation.resume(throwing: error) }
        }
    }
}
