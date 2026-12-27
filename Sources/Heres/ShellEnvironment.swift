import Foundation

/// Reads the environment the user's terminal has, from their login shell.
struct ShellEnvironment: Sendable {
    private static let shellsOwn: Set = ["PWD", "OLDPWD", "SHLVL", "_"]
    private static let homebrewFolders = ["/opt/homebrew/bin", "/usr/local/bin"]
    private static let systemPath = "/usr/bin:/bin:/usr/sbin:/sbin"

    private let shell: URL
    private let home: URL
    private let inherited: [String: String]
    private let timeout: Duration
    private let temporaryFolder: URL

    /// `temporaryFolder` holds the environment's file while it is read.
    init(shell: URL, home: URL, inherited: [String: String], timeout: Duration, temporaryFolder: URL = FileManager.default.temporaryDirectory) {
        self.shell = shell
        self.home = home
        self.inherited = inherited
        self.timeout = timeout
        self.temporaryFolder = temporaryFolder
    }

    /// The user's, from the password database's shell, or zsh without one, with 10 seconds to read it.
    static func ofUser() -> ShellEnvironment {
        let shell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) } ?? ""
        return ShellEnvironment(
            shell: URL(fileURLWithPath: shell.isEmpty ? "/bin/zsh" : shell), home: FileManager.default.homeDirectoryForCurrentUser,
            inherited: ProcessInfo.processInfo.environment, timeout: .seconds(10)
        )
    }

    /// The shell's environment without its own bookkeeping, or the inherited one with Homebrew's folders first on PATH when the shell gives none.
    func read() async -> [String: String] {
        (await shellsEnvironment() ?? fallback).filter { !Self.shellsOwn.contains($0.key) }
    }

    /// The executable file a bare name has in the PATH's absolute folders, or that a path has from `folder`.
    static func find(_ program: String, folder: URL, path: String) -> URL? {
        let candidates = if program.contains("/") {
            [program.hasPrefix("/") ? URL(fileURLWithPath: program) : folder.appendingPathComponent(program)]
        } else {
            path.split(separator: ":").filter { $0.hasPrefix("/") }.map { URL(fileURLWithPath: String($0), isDirectory: true).appendingPathComponent(program) }
        }
        return candidates.first { candidate in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: candidate.path, isDirectory: &isDirectory) && !isDirectory.boolValue
                && FileManager.default.isExecutableFile(atPath: candidate.path)
        }
    }

    private var fallback: [String: String] {
        let inheritedFolders = (inherited["PATH"] ?? Self.systemPath).split(separator: ":").map(String.init).filter { !Self.homebrewFolders.contains($0) }
        return inherited.merging(["PATH": (Self.homebrewFolders + inheritedFolders).joined(separator: ":")]) { $1 }
    }

    // through a file, so that neither what a profile prints nor a process that keeps the output open reaches the read
    private func shellsEnvironment() async -> [String: String]? {
        let file = temporaryFolder.appendingPathComponent("heres-environment-\(UUID().uuidString)", isDirectory: false)
        let descriptor = open(file.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return nil }
        close(descriptor)
        defer { unlink(file.path) }
        guard await run(writingTo: file), let data = try? Data(contentsOf: file), let environment = Self.parse(data), environment["PATH"] != nil else {
            return nil
        }
        return environment
    }

    // whether the shell ran the command to its end in time; a cancelled read ends the shell and deletes the file at once, as when Heres quits
    private func run(writingTo file: URL) async -> Bool {
        let process = Process()
        process.executableURL = shell
        // appending, since a profile's noclobber refuses to overwrite the file
        process.arguments = ["-l", "-i", "-c", "/usr/bin/env -0 >> '\(file.path.replacing("'", with: #"'\''"#))'"]
        process.currentDirectoryURL = home
        process.environment = inherited
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let (exits, exited) = AsyncStream.makeStream(of: Bool.self)
        process.terminationHandler = { exited.yield($0.terminationReason == .exit && $0.terminationStatus == 0); exited.finish() }
        do {
            try process.run()
        } catch {
            return false
        }
        let group = ProcessGroup(of: process), timeout = timeout
        return await withTaskCancellationHandler {
            let succeeded = await withTaskGroup(of: Bool?.self) { tasks in
                tasks.addTask {
                    for await succeeded in exits { return succeeded }
                    return nil
                }
                tasks.addTask {
                    try? await Task.sleep(for: timeout)
                    return nil
                }
                let first = await tasks.next() ?? nil
                tasks.cancelAll()
                return first
            }
            // an interactive shell ignores SIGTERM
            if succeeded == nil { group.signal(SIGKILL) }
            return succeeded ?? false
        } onCancel: {
            group.signal(SIGKILL)
            unlink(file.path)
        }
    }

    // NAME=value records that each end in NUL; nil for anything else
    private static func parse(_ data: Data) -> [String: String]? {
        guard data.last == 0 else { return nil }
        var environment: [String: String] = [:]
        for record in data.dropLast().split(separator: 0, omittingEmptySubsequences: false) {
            guard let separator = record.firstIndex(of: UInt8(ascii: "=")) else { return nil }
            environment[String(decoding: record[..<separator], as: UTF8.self)] = String(decoding: record[record.index(after: separator)...], as: UTF8.self)
        }
        return environment
    }
}
