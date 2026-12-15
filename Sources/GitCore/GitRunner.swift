import Dispatch
import Foundation

/// Runs git commands directly, without a shell, in a cleaned environment, with a timeout and an output cap.
public struct GitRunner: Sendable {
    /// The most stdin a command may send: it is written before git starts, so it must fit in a pipe's buffer.
    public static let inputLimit = 8 << 10
    private static let stderrLimit = 4 << 10
    private static let launchdPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    private let git: URL
    private let environment: [String: String]
    private let timeout: Duration
    private let outputLimit: Int
    private var gitDir: URL?

    /// Creates a runner whose commands see the given environment without its `GIT_*` variables, with an extended PATH, and never take optional locks or prompt.
    public init(git: URL, environment: [String: String], timeout: Duration = .seconds(20), outputLimit: Int = 20 << 20) {
        self.git = git
        self.environment = environment.filter { !$0.key.hasPrefix("GIT_") }.merging([
            "GIT_OPTIONAL_LOCKS": "0", "GIT_TERMINAL_PROMPT": "0", "PATH": Self.path(git: git, inherited: environment["PATH"]),
        ]) { $1 }
        self.timeout = timeout
        self.outputLimit = outputLimit
    }

    /// A runner that sets `GIT_DIR` for every command, which throws `folderHistoryMissing` once that folder is gone.
    public func withGitDir(_ gitDir: URL) -> GitRunner {
        var runner = self
        runner.gitDir = gitDir
        return runner
    }

    /// This runner without the git dir `withGitDir` set, so git finds the repo from the command's directory.
    var withoutGitDir: GitRunner {
        var runner = self
        runner.gitDir = nil
        return runner
    }

    /// Runs a command in a directory and returns its stdout as UTF-8, with invalid bytes replaced.
    public func run(_ command: GitCommand, in directory: URL) async throws(GitError) -> String {
        String(decoding: try await runBytes(command, in: directory), as: UTF8.self)
    }

    /// Runs a command like `run`, returning stdout's bytes undecoded.
    public func runBytes(_ command: GitCommand, in directory: URL) async throws(GitError) -> Data {
        try await execute(command, in: directory, writingTo: nil)
    }

    /// Runs a command like `run`, writing stdout to `file`, created or truncated, with no output limit; a failed command leaves what it wrote.
    public func run(_ command: GitCommand, in directory: URL, writingTo file: URL) async throws(GitError) {
        let handle: FileHandle
        do {
            guard FileManager.default.createFile(atPath: file.path, contents: nil) else { throw CocoaError(.fileWriteUnknown) }
            handle = try FileHandle(forWritingTo: file)
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not write \(file.path): \(error.localizedDescription)")
        }
        defer { try? handle.close() }
        _ = try await execute(command, in: directory, writingTo: handle)
    }

    private func execute(_ command: GitCommand, in directory: URL, writingTo file: FileHandle?) async throws(GitError) -> Data {
        var isDirectory: ObjCBool = false
        if let gitDir, !FileManager.default.fileExists(atPath: gitDir.path, isDirectory: &isDirectory) || !isDirectory.boolValue {
            throw .folderHistoryMissing(path: gitDir.path)
        }
        let process = Process()
        process.executableURL = git
        process.arguments = command.arguments
        process.currentDirectoryURL = directory
        // an empty allow list fails every transport, so a read can't fetch a partial clone's missing objects
        let base = gitDir.map { environment.merging(["GIT_DIR": $0.path]) { $1 } } ?? environment
        process.environment = (command.writes ? base : base.merging(["GIT_ALLOW_PROTOCOL": ""]) { $1 }).merging(command.environment) { $1 }
        let outputPipe = Pipe(), errorPipe = Pipe()
        process.standardOutput = file ?? outputPipe
        process.standardError = errorPipe
        process.standardInput = try Self.standardInput(command.input)
        let (exits, exited) = AsyncStream.makeStream(of: Int32.self)
        process.terminationHandler = { exited.yield($0.terminationStatus); exited.finish() }
        do {
            try process.run()
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not run \(git.path): \(error.localizedDescription)")
        }

        let output = file == nil ? Self.chunks(of: outputPipe.fileHandleForReading) : nil, errors = Self.chunks(of: errorPipe.fileHandleForReading)
        let (timeout, outputLimit) = (command.timeout ?? self.timeout, self.outputLimit)
        // ends git at the deadline even while the cooperative pool and the global queue are too busy to run the timeout task below
        let deadline = ContinuousClock.now + timeout, killer = DispatchSource.makeTimerSource(queue: Self.timeoutQueue)
        killer.setEventHandler { if process.isRunning { process.terminate() } }
        killer.schedule(deadline: .now() + .nanoseconds(Int(timeout / .nanoseconds(1))))
        killer.resume()
        defer { killer.cancel() }
        let outcome = await withTaskGroup(of: Event.self) { group in
            group.addTask {
                guard let output else { return .output(Data()) }
                return await Self.collectOutput(output, limit: outputLimit)
            }
            group.addTask { await Self.collectErrors(errors) }
            group.addTask {
                for await status in exits { return .exited(status) }
                return .cancelled
            }
            group.addTask {
                do { try await Task.sleep(for: timeout) } catch { return .cancelled }
                return .failed(.timeout)
            }
            var stdout: Data?, stderr: Data?, status: Int32?
            while let event = await group.next() {
                switch event {
                case .output(let data): stdout = data
                case .errors(let data): stderr = data
                case .exited(let code): status = code
                case .failed(let error): group.cancelAll(); return Outcome.failed(error)
                case .cancelled: group.cancelAll(); return Outcome.failed(.failed(exitCode: -1, stderr: "The git command was cancelled."))
                }
                if let stdout, let stderr, let status {
                    group.cancelAll()
                    return Outcome.finished(status: status, stdout: stdout, stderr: stderr)
                }
            }
            return Outcome.failed(.failed(exitCode: -1, stderr: "The git command ended without a result."))
        }

        switch outcome {
        case .finished(let status, let stdout, let stderr):
            if process.terminationReason == .uncaughtSignal, ContinuousClock.now >= deadline { throw .timeout }
            guard command.allowedExitCodes.contains(status) else {
                throw .failed(exitCode: status, stderr: String(decoding: stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            }
            return stdout
        case .failed(let error):
            if process.isRunning { process.terminate() }
            throw error
        }
    }

    // a serial queue gets a thread when the global queue's are all busy
    private static let timeoutQueue = DispatchQueue(label: "GitRunner.timeout")

    private enum Event: Sendable {
        case output(Data), errors(Data), exited(Int32), failed(GitError), cancelled
    }

    private enum Outcome: Sendable {
        case finished(status: Int32, stdout: Data, stderr: Data)
        case failed(GitError)
    }

    // apps opened from the Finder inherit launchd's PATH, which lacks the Homebrew tools hooks, filters and credential helpers may run
    private static func path(git: URL, inherited: String?) -> String {
        let entries = [git.deletingLastPathComponent().path, "/opt/homebrew/bin", "/usr/local/bin"]
            + (inherited ?? launchdPath).split(separator: ":").map(String.init)
        var seen: Set<String> = []
        return entries.filter { seen.insert($0).inserted }.joined(separator: ":")
    }

    private static func standardInput(_ input: String?) throws(GitError) -> Any {
        guard let input else { return FileHandle.nullDevice }
        let data = Data(input.utf8)
        precondition(data.count <= inputLimit, "git's stdin must fit in a pipe's buffer")
        let pipe = Pipe()
        do {
            try pipe.fileHandleForWriting.write(contentsOf: data)
            try pipe.fileHandleForWriting.close()
        } catch {
            throw .failed(exitCode: -1, stderr: "Could not write git's input: \(error.localizedDescription)")
        }
        return pipe
    }

    private static func chunks(of handle: FileHandle) -> AsyncThrowingStream<Data, any Error> {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: Data.self)
        DispatchQueue.global().async {
            do {
                while let chunk = try handle.read(upToCount: 1 << 16), !chunk.isEmpty {
                    continuation.yield(chunk)
                }
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
        return stream
    }

    private static func collectOutput(_ chunks: AsyncThrowingStream<Data, any Error>, limit: Int) async -> Event {
        var data = Data()
        do {
            for try await chunk in chunks {
                data.append(chunk)
                if data.count > limit { return .failed(.outputTooLarge) }
            }
        } catch {
            return .failed(.failed(exitCode: -1, stderr: "Could not read git's output: \(error.localizedDescription)"))
        }
        return Task.isCancelled ? .cancelled : .output(data)
    }

    private static func collectErrors(_ chunks: AsyncThrowingStream<Data, any Error>) async -> Event {
        var data = Data()
        do {
            // reads to the end past the limit, so a chatty command never blocks on a full pipe
            for try await chunk in chunks where data.count < stderrLimit {
                data.append(chunk.prefix(stderrLimit - data.count))
            }
        } catch {
            return .failed(.failed(exitCode: -1, stderr: "Could not read git's errors: \(error.localizedDescription)"))
        }
        return Task.isCancelled ? .cancelled : .errors(data)
    }
}
