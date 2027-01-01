import Foundation
import Darwin

public struct ShellResult: Equatable, Sendable {
    public let exitCode: Int32
    public let stdout: Data
    public let stderr: Data
    public let timedOut: Bool

    public init(exitCode: Int32, stdout: Data, stderr: Data, timedOut: Bool) {
        self.exitCode = exitCode
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }

    public var stdoutString: String {
        String(data: stdout, encoding: .utf8) ?? ""
    }

    public var stderrString: String {
        String(data: stderr, encoding: .utf8) ?? ""
    }
}

private final class ProcessRunState: @unchecked Sendable {
    private let lock = NSLock()
    let process: Process
    private var didResume = false
    private var didTimeOut = false
    private var stdoutData = Data()
    private var stderrData = Data()

    init(process: Process) {
        self.process = process
    }

    func setStdout(_ data: Data) {
        lock.lock()
        stdoutData = data
        lock.unlock()
    }

    func setStderr(_ data: Data) {
        lock.lock()
        stderrData = data
        lock.unlock()
    }

    func markTimedOutAndTerminate() {
        lock.lock()
        didTimeOut = true
        let running = process.isRunning
        let pid = process.processIdentifier
        lock.unlock()

        guard running else { return }
        process.terminate()
        if pid > 0 {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self = self else { return }
                self.lock.lock()
                let stillRunning = self.process.isRunning
                self.lock.unlock()
                if stillRunning {
                    kill(pid, SIGKILL)
                }
            }
        }
    }

    func makeResult(exitCode: Int32) -> ShellResult {
        lock.lock()
        defer { lock.unlock() }
        return ShellResult(
            exitCode: exitCode,
            stdout: stdoutData,
            stderr: stderrData,
            timedOut: didTimeOut
        )
    }

    func claimResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !didResume else { return false }
        didResume = true
        return true
    }
}

public enum ShellRunner {
    /// Executes an executable with an explicit argument array (never `/bin/sh -c`).
    /// Drains stdout/stderr concurrently to avoid pipe deadlocks and enforces timeout + Task cancellation.
    public static func run(
        executable: URL,
        arguments: [String],
        timeout: TimeInterval = 5.0
    ) async throws -> ShellResult {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let state = ProcessRunState(process: process)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let finishOnce: (Result<ShellResult, Error>) -> Void = { result in
                    guard state.claimResume() else { return }
                    continuation.resume(with: result)
                }

                let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
                timer.schedule(deadline: .now() + max(0.05, timeout))
                timer.setEventHandler {
                    state.markTimedOutAndTerminate()
                }

                let readGroup = DispatchGroup()

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    try? stdoutPipe.fileHandleForReading.close()
                    state.setStdout(data)
                    readGroup.leave()
                }

                readGroup.enter()
                DispatchQueue.global(qos: .utility).async {
                    let data = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    try? stderrPipe.fileHandleForReading.close()
                    state.setStderr(data)
                    readGroup.leave()
                }

                process.terminationHandler = { proc in
                    timer.cancel()
                    let status = proc.terminationStatus
                    readGroup.notify(queue: DispatchQueue.global(qos: .utility)) {
                        finishOnce(.success(state.makeResult(exitCode: status)))
                    }
                }

                do {
                    try process.run()
                    timer.resume()
                    if Task.isCancelled {
                        state.markTimedOutAndTerminate()
                    }
                } catch {
                    timer.cancel()
                    try? stdoutPipe.fileHandleForWriting.close()
                    try? stderrPipe.fileHandleForWriting.close()
                    finishOnce(.failure(error))
                }
            }
        } onCancel: {
            state.markTimedOutAndTerminate()
        }
    }
}
