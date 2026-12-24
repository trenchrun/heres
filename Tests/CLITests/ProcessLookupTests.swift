import Foundation
import GitCore
import Testing
@testable import ProcessLookup

private func table(_ entries: [Int32: ProcessEntry]) -> (Int32) -> ProcessEntry? {
    { entries[$0] }
}

@Suite struct ProcessLookupTests {
    @Test func aHookWhoseParentIsClaudeFindsClaude() {
        let found = ProcessLookup.nearestNonShell(from: 500, entry: table([500: ProcessEntry(parent: 400, name: "claude", started: 11)]))

        #expect(found == SessionProcess(pid: 500, started: 11))
    }

    @Test func aShellBetweenTheHookAndClaudeIsPassed() {
        let found = ProcessLookup.nearestNonShell(from: 600, entry: table([
            600: ProcessEntry(parent: 500, name: "sh", started: 12),
            500: ProcessEntry(parent: 400, name: "claude", started: 11),
        ]))

        #expect(found == SessionProcess(pid: 500, started: 11))
    }

    @Test func aLoginShellAndAnotherShellArePassed() {
        let found = ProcessLookup.nearestNonShell(from: 700, entry: table([
            700: ProcessEntry(parent: 600, name: "-zsh", started: 13),
            600: ProcessEntry(parent: 500, name: "bash", started: 12),
            500: ProcessEntry(parent: 400, name: "claude", started: 11),
        ]))

        #expect(found == SessionProcess(pid: 500, started: 11))
    }

    @Test func aChainOfShellsReachingLaunchdFindsNothing() {
        let found = ProcessLookup.nearestNonShell(from: 600, entry: table([
            600: ProcessEntry(parent: 500, name: "zsh", started: 12),
            500: ProcessEntry(parent: 1, name: "fish", started: 11),
            1: ProcessEntry(parent: 0, name: "launchd", started: 1),
        ]))

        #expect(found == nil)
    }

    @Test func aMissingEntryFindsNothing() {
        let found = ProcessLookup.nearestNonShell(from: 600, entry: table([600: ProcessEntry(parent: 500, name: "dash", started: 12)]))

        #expect(found == nil)
    }

    @Test func aRunningProcessRunsUntilItIsTerminatedAndWaitedFor() throws {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["30"]
        try sleep.run()
        defer { if sleep.isRunning { sleep.terminate() } }
        let started = try #require(ProcessLookup.entry(sleep.processIdentifier)).started
        let recorded = SessionProcess(pid: sleep.processIdentifier, started: started)

        let whileRunning = ProcessLookup.isRunning(recorded)
        let restarted = ProcessLookup.isRunning(SessionProcess(pid: recorded.pid, started: started + 1))
        sleep.terminate()
        sleep.waitUntilExit()
        let afterExit = ProcessLookup.isRunning(recorded)

        #expect(whileRunning)
        #expect(!restarted)
        #expect(!afterExit)
    }

    @Test func aListeningSocketIsFoundWithItsProcessAndFolderUntilItCloses() throws {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        try #require(descriptor >= 0)
        var isOpen = true
        defer { if isOpen { close(descriptor) } }
        var address = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        try withUnsafeMutablePointer(to: &address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                try #require(bind(descriptor, address, length) == 0)
                try #require(getsockname(descriptor, address, &length) == 0)
            }
        }
        let port = Int(UInt16(bigEndian: address.sin_port)), own = getpid()

        let bound = ProcessLookup.listeners().filter { $0.pid == own && $0.port == port }
        try #require(listen(descriptor, 1) == 0)
        let listening = ProcessLookup.listeners().filter { $0.pid == own && $0.port == port }
        close(descriptor)
        isOpen = false
        let closed = ProcessLookup.listeners().filter { $0.pid == own && $0.port == port }

        #expect(bound.isEmpty)
        #expect(listening.count == 1)
        #expect(listening.first?.started == ProcessLookup.entry(own)?.started)
        #expect(listening.first?.folder.map(RepoKey.init) == RepoKey(root: FileManager.default.currentDirectoryPath))
        #expect(closed.isEmpty)
    }
}
