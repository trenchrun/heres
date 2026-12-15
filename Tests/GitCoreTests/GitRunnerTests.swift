import Foundation
import Testing
import GitCore

@Suite struct GitRunnerTests {
    @Test func killsACommandPastTheTimeout() async throws {
        try await withTemporaryDirectory { dir in
            let sleeper = try makeScript(in: dir, body: "exec /bin/sleep 10")
            let runner = GitRunner(git: sleeper, environment: [:], timeout: .milliseconds(200))

            await #expect(throws: GitError.timeout) { try await runner.run(.refs, in: dir) }
        }
    }

    @Test func anActionCommandRunsPastTheRunnersTimeout() async throws {
        try await withTemporaryDirectory { dir in
            let sleeper = try makeScript(in: dir, body: "exec /bin/sleep 0.4")
            let runner = GitRunner(git: sleeper, environment: [:], timeout: .milliseconds(200))

            #expect(try await runner.run(.fetchAll, in: dir) == "")
        }
    }

    @Test func killsACommandPastTheOutputLimit() async throws {
        try await withTemporaryDirectory { dir in
            let runner = GitRunner(git: URL(fileURLWithPath: "/usr/bin/yes"), environment: [:], outputLimit: 64 << 10)

            await #expect(throws: GitError.outputTooLarge) { try await runner.run(.refs, in: dir) }
        }
    }

    @Test func throwsFailedForAnExitCodeTheCommandDoesNotAllow() async throws {
        try await withTemporaryDirectory { dir in
            let runner = GitRunner(git: URL(fileURLWithPath: "/usr/bin/false"), environment: [:])

            await #expect(throws: GitError.failed(exitCode: 1, stderr: "")) { try await runner.run(.refs, in: dir) }
        }
    }

    @Test func returnsTheOutputForAnExitCodeTheCommandAllows() async throws {
        try await withTemporaryDirectory { dir in
            let runner = GitRunner(git: URL(fileURLWithPath: "/usr/bin/false"), environment: [:])

            let output = try await runner.run(.head, in: dir)

            #expect(output == "")
        }
    }

    @Test func trimsTheStderrOfAFailedCommandToFourKilobytes() async throws {
        try await withTemporaryDirectory { dir in
            let noisy = try makeScript(in: dir, body: "/usr/bin/head -c 1048576 /dev/zero | /usr/bin/tr '\\0' e >&2; exit 3")
            let runner = GitRunner(git: noisy, environment: [:])

            await #expect(throws: GitError.failed(exitCode: 3, stderr: String(repeating: "e", count: 4096))) {
                try await runner.run(.refs, in: dir)
            }
        }
    }

    @Test func passesTheCommandInputOnStdin() async throws {
        try await withTemporaryDirectory { dir in
            let cat = try makeScript(in: dir, body: "exec /bin/cat")
            let runner = GitRunner(git: cat, environment: [:])

            #expect(try await runner.run(.blobCheck([CommitHash("abcd"), CommitHash("ef01")]), in: dir) == "abcd\nef01\n")
        }
    }

    @Test func replacesInvalidUTF8InTheOutput() async throws {
        try await withTemporaryDirectory { dir in
            let printer = try makeScript(in: dir, body: "printf 'caf\\303\\251 \\377!'")
            let runner = GitRunner(git: printer, environment: [:])

            #expect(try await runner.run(.refs, in: dir) == "café \u{FFFD}!")
        }
    }

    @Test func dropsInheritedGitVariables() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: ["GIT_DIR": "/elsewhere/.git", "GIT_INDEX_FILE": "/elsewhere/index", "KEPT": "1"])

            let variables = try await runner.run(.refs, in: dir).split(separator: "\n")

            #expect(!variables.contains { $0.hasPrefix("GIT_DIR=") || $0.hasPrefix("GIT_INDEX_FILE=") })
            #expect(variables.contains("KEPT=1"))
        }
    }

    @Test func aCommandsOwnEnvironmentReachesGitWithoutTheInheritedGitVariables() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: ["GIT_DIR": "/elsewhere/.git", "GIT_INDEX_FILE": "/elsewhere/index", "GIT_AUTHOR_DATE": "@1 +0000"])

            let variables = try await runner.run(.writeTree(index: "/tmp/index"), in: dir).split(separator: "\n")

            #expect(variables.filter { $0.hasPrefix("GIT_INDEX_FILE=") } == ["GIT_INDEX_FILE=/tmp/index"])
            #expect(!variables.contains { $0.hasPrefix("GIT_DIR=") || $0.hasPrefix("GIT_AUTHOR_DATE=") })
        }
    }

    @Test func pathStartsWithGitsDirectoryAndHomebrewBeforeTheInheritedEntries() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: ["PATH": "/usr/local/bin:/custom/bin:/usr/bin:/custom/bin"])

            let variables = try await runner.run(.refs, in: dir).split(separator: "\n")

            #expect(variables.filter { $0.hasPrefix("PATH=") } == ["PATH=\(dir.path):/opt/homebrew/bin:/usr/local/bin:/custom/bin:/usr/bin"])
        }
    }

    @Test func pathFallsBackToLaunchdsDefaultWithoutAnInheritedPath() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: [:])

            let variables = try await runner.run(.refs, in: dir).split(separator: "\n")

            #expect(variables.filter { $0.hasPrefix("PATH=") } == ["PATH=\(dir.path):/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"])
        }
    }

    @Test func disablesOptionalLocksAndTerminalPrompts() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: ["GIT_OPTIONAL_LOCKS": "1"])

            let variables = try await runner.run(.refs, in: dir).split(separator: "\n")

            #expect(variables.filter { $0.hasPrefix("GIT_") }.sorted() == ["GIT_ALLOW_PROTOCOL=", "GIT_OPTIONAL_LOCKS=0", "GIT_TERMINAL_PROMPT=0"])
        }
    }

    @Test func aReadRunsWithEveryTransportDisallowed() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: [:])

            let variables = try await runner.run(.refs, in: dir).split(separator: "\n")

            #expect(variables.filter { $0.hasPrefix("GIT_ALLOW_PROTOCOL=") } == ["GIT_ALLOW_PROTOCOL="])
        }
    }

    @Test func aWritingCommandRunsWithoutTheTransportBlock() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: [:])

            let variables = try await runner.run(.fetchAll, in: dir).split(separator: "\n")

            #expect(!variables.contains { $0.hasPrefix("GIT_ALLOW_PROTOCOL=") })
        }
    }

    @Test func streamingToAFileWritesEveryBytePastTheOutputLimit() async throws {
        try await withTemporaryDirectory { dir in
            let source = dir.appendingPathComponent("source.bin"), destination = dir.appendingPathComponent("saved.bin")
            var bytes = Data(count: 25 << 20)
            for index in stride(from: 0, to: bytes.count, by: 4093) { bytes[index] = UInt8(truncatingIfNeeded: index / 4093) }
            try bytes.write(to: source)
            let cat = try makeScript(in: dir, body: "exec /bin/cat '\(source.path)'")
            let runner = GitRunner(git: cat, environment: [:])

            try await runner.run(.filteredBlob(try CommitHash("abcd"), path: try RepoPath("a.bin")), in: dir, writingTo: destination)

            #expect(try Data(contentsOf: destination) == bytes)
        }
    }

    @Test func streamingToAFileReplacesWhatTheFileHeld() async throws {
        try await withTemporaryDirectory { dir in
            let destination = dir.appendingPathComponent("saved.txt")
            try Data("an older and longer content\n".utf8).write(to: destination)
            let printer = try makeScript(in: dir, body: "printf 'new'")
            let runner = GitRunner(git: printer, environment: [:])

            try await runner.run(.filteredBlob(try CommitHash("abcd"), path: try RepoPath("a.txt")), in: dir, writingTo: destination)

            #expect(try Data(contentsOf: destination) == Data("new".utf8))
        }
    }

    @Test func streamingToAFileThrowsTheExitCodeAndStderrOfAFailedCommand() async throws {
        try await withTemporaryDirectory { dir in
            let failing = try makeScript(in: dir, body: "echo 'fatal: bad object' >&2; exit 128")
            let runner = GitRunner(git: failing, environment: [:])

            await #expect(throws: GitError.failed(exitCode: 128, stderr: "fatal: bad object")) {
                let command = GitCommand.filteredBlob(try CommitHash("abcd"), path: try RepoPath("a.txt"))
                try await runner.run(command, in: dir, writingTo: dir.appendingPathComponent("saved"))
            }
        }
    }

    @Test func anInheritedAllowedProtocolListReachesNoCommand() async throws {
        try await withTemporaryDirectory { dir in
            let env = try makeScript(in: dir, body: "exec /usr/bin/env")
            let runner = GitRunner(git: env, environment: ["GIT_ALLOW_PROTOCOL": "file:https"])

            let read = try await runner.run(.refs, in: dir).split(separator: "\n")
            let write = try await runner.run(.fetchAll, in: dir).split(separator: "\n")

            #expect(read.filter { $0.hasPrefix("GIT_ALLOW_PROTOCOL=") } == ["GIT_ALLOW_PROTOCOL="])
            #expect(!write.contains { $0.hasPrefix("GIT_ALLOW_PROTOCOL=") })
        }
    }
}

private func withTemporaryDirectory(_ body: (URL) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("GitRunnerTests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: dir) }
    try await body(dir)
}

private func makeScript(in dir: URL, body: String) throws -> URL {
    let url = dir.appendingPathComponent("fake-git-\(UUID().uuidString)")
    guard FileManager.default.createFile(atPath: url.path, contents: Data("#!/bin/sh\n\(body)\n".utf8), attributes: [.posixPermissions: 0o755]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    return url
}
