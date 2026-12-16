import Foundation
import Testing
@testable import Heres

func stubProgram(_ script: String) throws -> (folder: URL, program: URL) {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-setup-\(UUID().uuidString)", isDirectory: true)
    let program = folder.appendingPathComponent("xcode-select")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data("#!/bin/sh\n\(script)\n".utf8).write(to: program)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: program.path)
    return (folder, program)
}

private let claudeApp = URL(fileURLWithPath: "/Applications/Claude.app", isDirectory: true)
private let home = URL(fileURLWithPath: "/Users/you", isDirectory: true)

@Suite struct SetupChecksTests {
    @Test(arguments: [false, true], [false, true])
    func aFirstLaunchWins(needsModeChoice: Bool, gitMissing: Bool) {
        #expect(SetupReason.atLaunch(firstLaunch: true, needsModeChoice: needsModeChoice, gitMissing: gitMissing) == .first)
    }

    @Test(arguments: [false, true])
    func aModeToChooseComesBeforeGit(gitMissing: Bool) {
        #expect(SetupReason.atLaunch(firstLaunch: false, needsModeChoice: true, gitMissing: gitMissing) == .mode)
    }

    @Test func missingGitOpensTheAssistant() {
        #expect(SetupReason.atLaunch(firstLaunch: false, needsModeChoice: false, gitMissing: true) == .git)
    }

    @Test func nothingToSetUpOpensNothing() {
        #expect(SetupReason.atLaunch(firstLaunch: false, needsModeChoice: false, gitMissing: false) == nil)
    }

    @Test func aTranslocatedBundleIsTranslocated() {
        let bundle = URL(fileURLWithPath: "/private/var/folders/x/T/AppTranslocation/2F3A-41B6/d/Heres.app", isDirectory: true)

        #expect(AppLocation.check(bundleURL: bundle) == .translocated)
    }

    @Test func aTemporaryFolderIsStable() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("heres-setup-\(UUID().uuidString)/Heres.app", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder.deletingLastPathComponent()) }

        #expect(AppLocation.check(bundleURL: folder) == .stable)
    }

    @Test(arguments: ["/Applications/Heres.app", "/Users/you/Applications/Heres.app", "/Users/you/Downloads/Heres.app"])
    func noClaudeAppIsNotInstalledWhereverHeresRuns(bundle: String) {
        let state = ClaudeAppState.check(claudeApp: nil, bundleURL: URL(fileURLWithPath: bundle, isDirectory: true), home: home)

        #expect(state == .notInstalled)
    }

    @Test(arguments: ["/Applications/Heres.app", "/Users/you/Applications/Heres.app", "/Users/you/Applications/Heres.app/"])
    func heresInAnApplicationsFolderIsReady(bundle: String) {
        let state = ClaudeAppState.check(claudeApp: claudeApp, bundleURL: URL(fileURLWithPath: bundle, isDirectory: true), home: home)

        #expect(state == .ready)
    }

    @Test(arguments: [
        "/Users/you/Downloads/Heres.app", "/private/var/folders/x/T/AppTranslocation/2F3A-41B6/d/Heres.app", "/Volumes/Heres/Heres.app",
        "/Users/someone/Applications/Heres.app", "/Applications/Utilities/Heres.app",
    ])
    func heresElsewhereIsElsewhere(bundle: String) {
        let state = ClaudeAppState.check(claudeApp: claudeApp, bundleURL: URL(fileURLWithPath: bundle, isDirectory: true), home: home)

        #expect(state == .elsewhere)
    }

    @Test func aLinkToHeresInEitherApplicationsFolderIsReady() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-setup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home", isDirectory: true), links = root.appendingPathComponent("links", isDirectory: true)
        let installed = home.appendingPathComponent("Applications/Heres.app", isDirectory: true)
        try FileManager.default.createDirectory(at: installed, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: links, withIntermediateDirectories: true)
        let toHome = links.appendingPathComponent("Home.app"), toSystem = links.appendingPathComponent("System.app")
        try FileManager.default.createSymbolicLink(at: toHome, withDestinationURL: installed)
        try FileManager.default.createSymbolicLink(atPath: toSystem.path, withDestinationPath: "/Applications/Heres.app")

        #expect(ClaudeAppState.check(claudeApp: claudeApp, bundleURL: toHome, home: home) == .ready)
        #expect(ClaudeAppState.check(claudeApp: claudeApp, bundleURL: toSystem, home: home) == .ready)
    }

    @Test func aLinkToHeresElsewhereIsElsewhere() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-setup-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let home = root.appendingPathComponent("home", isDirectory: true), downloaded = home.appendingPathComponent("Downloads/Heres.app", isDirectory: true)
        try FileManager.default.createDirectory(at: downloaded, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: home.appendingPathComponent("Applications"), withIntermediateDirectories: true)
        let link = home.appendingPathComponent("Applications/Heres.app")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: downloaded)

        #expect(ClaudeAppState.check(claudeApp: claudeApp, bundleURL: link, home: home) == .elsewhere)
    }

    @Test(arguments: [
        (0, "xcode-select: note: install requested for command line developer tools\n"),
        (1, "xcode-select: error: command line tools are already installed, use \"Software Update\" in System Settings to install updates\n"),
        (0, ""),
    ] as [(Int32, String)])
    func aRunCountsAsRequested(exitCode: Int32, output: String) {
        #expect((try? GitToolsInstaller.outcome(exitCode: exitCode, output: output).get()) != nil)
    }

    @Test func noInstallCouldBeRequestedFailsWithTheOutput() {
        let output = "xcode-select: error: no install could be requested (perhaps no UI is present), please install manually from 'developer.apple.com'.\n"

        let outcome = GitToolsInstaller.outcome(exitCode: 1, output: output)

        #expect(outcome.failure == SetupError(message: output.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    @MainActor @Test func aRequestRunsInstallAndIsRemembered() async throws {
        let (folder, program) = try stubProgram("echo \"$@\" > \"$(dirname \"$0\")/arguments\"\necho 'xcode-select: note: install requested' >&2")
        defer { try? FileManager.default.removeItem(at: folder) }
        let installer = GitToolsInstaller(xcodeSelect: program)

        try await installer.request()

        #expect(installer.requested)
        #expect(try String(contentsOf: folder.appendingPathComponent("arguments"), encoding: .utf8) == "--install\n")
    }

    @MainActor @Test func aFailedRequestIsntRemembered() async throws {
        let (folder, program) = try stubProgram("echo 'xcode-select: error: no install could be requested' >&2\nexit 1")
        defer { try? FileManager.default.removeItem(at: folder) }
        let installer = GitToolsInstaller(xcodeSelect: program)

        await #expect(throws: SetupError(message: "xcode-select: error: no install could be requested")) { try await installer.request() }
        #expect(!installer.requested)
    }
}

private extension Result {
    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
