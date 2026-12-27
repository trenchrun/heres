import Foundation
import GitCore
import Testing
@testable import ProcessLookup

private func listeningSocket(on address: String) throws -> (descriptor: Int32, port: Int) {
    let isIPv6 = address.contains(":"), descriptor = socket(isIPv6 ? AF_INET6 : AF_INET, SOCK_STREAM, 0)
    try #require(descriptor >= 0)
    var ipv4 = sockaddr_in(), ipv6 = sockaddr_in6(), port: in_port_t = 0
    ipv4.sin_family = sa_family_t(AF_INET)
    ipv6.sin6_family = sa_family_t(AF_INET6)
    try #require(isIPv6 ? inet_pton(AF_INET6, address, &ipv6.sin6_addr) == 1 : inet_pton(AF_INET, address, &ipv4.sin_addr) == 1)
    func bindAndListen<Address>(_ address: inout Address) throws {
        var length = socklen_t(MemoryLayout<Address>.size)
        try withUnsafeMutablePointer(to: &address) { pointer in
            try pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                try #require(bind(descriptor, address, length) == 0)
                try #require(listen(descriptor, 1) == 0)
                try #require(getsockname(descriptor, address, &length) == 0)
            }
        }
    }
    if isIPv6 {
        try bindAndListen(&ipv6)
        port = ipv6.sin6_port
    } else {
        try bindAndListen(&ipv4)
        port = ipv4.sin_port
    }
    return (descriptor, Int(UInt16(bigEndian: port)))
}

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

    @Test func aPIDGivesItsProcessWhileItRuns() throws {
        let sleep = Process()
        sleep.executableURL = URL(fileURLWithPath: "/bin/sleep")
        sleep.arguments = ["30"]
        try sleep.run()
        defer { if sleep.isRunning { sleep.terminate() } }
        let pid = sleep.processIdentifier

        let running = try #require(ProcessLookup.process(pid))
        let isRunning = ProcessLookup.isRunning(running)
        sleep.terminate()
        sleep.waitUntilExit()

        #expect(running.pid == pid)
        #expect(isRunning)
        #expect(ProcessLookup.process(pid) == nil)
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

    @Test func aListenerHasItsProcessGroup() throws {
        let (descriptor, port) = try listeningSocket(on: "127.0.0.1")
        defer { close(descriptor) }

        let listener = ProcessLookup.listeners().first { $0.pid == getpid() && $0.port == port }

        #expect(listener?.group == getpgrp())
    }

    @Test(arguments: ["0.0.0.0", "127.0.0.1", "::", "::1"])
    func aPortTakenOnAnyAddressIsntFreeUntilItCloses(address: String) throws {
        let (descriptor, port) = try listeningSocket(on: address)

        let taken = ProcessLookup.isFree(port: port)
        close(descriptor)
        let closed = ProcessLookup.isFree(port: port)

        #expect(!taken)
        #expect(closed)
    }

    @Test(arguments: [-1, 0, 65_536])
    func aNumberThatIsntAPortIsntFree(port: Int) {
        #expect(!ProcessLookup.isFree(port: port))
    }

    @Test func aFreePortIsFree() throws {
        let port = try #require(ProcessLookup.freePort())

        #expect(ProcessLookup.isFree(port: port))
    }
}
