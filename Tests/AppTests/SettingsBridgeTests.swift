import AppKit
import Foundation
import GitCore
import Testing
@testable import Heres

private let linksText = "---\nname: heres-links\ndescription: Cite history as links.\n---\n\n# Heres links\n"
private let hiddenLinksText = "---\nname: heres-links\ndescription: Cite history as links.\ndisable-model-invocation: true\n---\n\n# Heres links\n"
private let defaultSettings: [String: JSONValue] = [
    "links": .bool(true), "promptHook": .bool(true), "sizeLimit": .number(25_000), "quotedLines": .bool(true), "mcpPush": .bool(true),
    "mcpPlaceTools": .bool(true), "mcpSelectionTools": .bool(true), "mcpReviewTools": .bool(true), "mcpWorktreeTools": .bool(true),
    "agentStatus": .bool(true), "taskDescriptions": .bool(false), "dockBadge": .bool(false),
]
private let defaultValues: JSONValue = values([:])
private let defaultFile = defaultSettings.merging(["version": .number(1)]) { $1 }
private let now = Date(timeIntervalSince1970: 1_796_133_802)
private let commonDir = "/repos/one/.git"

private func values(_ changes: [String: JSONValue]) -> JSONValue {
    .object(defaultSettings.merging(changes) { $1 })
}

private struct Folders {
    let root: URL
    var bundled: URL { root.appendingPathComponent("bundle/skills", isDirectory: true) }
    var support: URL { root.appendingPathComponent("support", isDirectory: true) }
    var installed: URL { support.appendingPathComponent("skills", isDirectory: true) }
    var settingsFile: URL { support.appendingPathComponent("settings.json", isDirectory: false) }
    var modesFile: URL { support.appendingPathComponent("modes.json", isDirectory: false) }
    var sessions: URL { support.appendingPathComponent("sessions", isDirectory: true) }
    var app: URL { root.appendingPathComponent("Applications/Heres.app", isDirectory: true) }
    var tools: URL { root.appendingPathComponent("tools", isDirectory: true) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-settings-\(UUID().uuidString)", isDirectory: true)
        try write("---\nname: heres\ndescription: Use Heres on request.\n---\n\n# Heres\n", to: bundled.appendingPathComponent("heres/SKILL.md"))
        try write(linksText, to: bundled.appendingPathComponent("heres-links/SKILL.md"))
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    }

    @MainActor func bridge(agentStatus: AgentStatusStore? = nil, setup: SetupServices? = nil) -> (SettingsBridge, AgentSkills) {
        let skills = AgentSkills(bundled: bundled, folder: installed)
        let modes = ModeStore(fileURL: modesFile)
        return (SettingsBridge(fileURL: settingsFile, skills: skills, agentStatus: agentStatus ?? store(), modes: modes, setup: setup ?? services()), skills)
    }

    // nothing is found by default, Connect's question answers no, Heres 0.5.0 can install updates, and opening a file succeeds
    @MainActor func services(
        runner: ScriptedRunner = ScriptedRunner([]), confirm: Bool = false, updates: UpdateChecker = updateChecker().0,
        checkForUpdates: @escaping () -> Void = {}, claudeApp: URL? = nil, opened: Opened = Opened()
    ) -> SetupServices {
        SetupServices(
            gitCandidates: [tools.appendingPathComponent("git")],
            developerTools: DeveloperTools(environment: [:], selectLink: tools.appendingPathComponent("select"), defaultFolders: []),
            bundleURL: app, home: root, claudeCandidates: [tools.appendingPathComponent("claude")], claudeRunner: { _ in runner },
            gitTools: GitToolsInstaller(xcodeSelect: tools.appendingPathComponent("xcode-select")), pasteboard: NSPasteboard(name: .init("heres-\(UUID())")),
            openFolder: {}, confirm: { _, _ in confirm }, updates: updates, checkForUpdates: checkForUpdates, findClaudeApp: { claudeApp },
            open: { file, app in try opened.open(file, app) })
    }

    func tool(_ name: String, _ script: String = "") throws {
        let file = tools.appendingPathComponent(name)
        try write("#!/bin/sh\n\(script)\n", to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
    }

    @MainActor func store() -> AgentStatusStore {
        AgentStatusStore(folder: sessions, settingsFile: settingsFile, isRunning: { _ in true }, now: { now })
    }

    func record(state: AgentSession.State = .working, task: String? = nil, fromPrompt: Bool = false) throws {
        try AgentSession(
            id: "a", cwd: "/repos/one", worktree: "/repos/one", commonDir: commonDir, state: state, since: now, at: now,
            process: SessionProcess(pid: 4_242, started: 1_796_000_000_000_000), task: task, taskFromPrompt: fromPrompt
        ).write(in: sessions)
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func storedSettings() throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: settingsFile))
    }

    func storedModes() throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: modesFile))
    }

    func installedLinks() throws -> String {
        try String(contentsOf: installed.appendingPathComponent("heres-links/SKILL.md"), encoding: .utf8)
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor private func updateChecker(eligibility: Eligibility = .canInstall) -> (UpdateChecker, UserDefaults) {
    let suite = "heres-settings-updates-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    let checker = UpdateChecker(
        feed: URL(string: "https://api.github.test/repos/trenchrun/heres/releases/latest")!, current: AppVersion("0.5.0")!, eligibility: eligibility,
        defaults: defaults, session: .shared, now: { now }
    )
    return (checker, defaults)
}

@MainActor private final class Calls {
    var count = 0
}

@MainActor private final class Opened {
    var files: [(file: URL, app: URL)] = []
    var failure: OpenFailure?

    func open(_ file: URL, _ app: URL) throws {
        if let failure { throw failure }
        files.append((file, app))
    }
}

private struct OpenFailure: LocalizedError {
    var errorDescription: String? { "The application “Claude” could not be launched because a miscellaneous error occurred." }
}

private let claudeApp = URL(fileURLWithPath: "/Applications/Claude.app", isDirectory: true)

private func data(_ reply: BridgeReply) throws -> [String: JSONValue] {
    guard case .success(let data) = reply else { throw ReplyFailure(reply: reply) }
    return data
}

private func string(_ value: JSONValue?) -> String? {
    guard case .string(let string) = value else { return nil }
    return string
}

@MainActor private func sessions(_ store: AgentStatusStore) -> [JSONValue] {
    guard case .array(let sessions) = store.replyData(commonDir: commonDir)["sessions"] else { return [] }
    return sessions
}

@MainActor private func tasks(_ store: AgentStatusStore) -> [JSONValue?] {
    sessions(store).map { session in
        guard case .object(let fields) = session else { return nil }
        return fields["task"]
    }
}

private func customized(_ reply: [String: JSONValue], _ mode: Mode) -> JSONValue? {
    guard case .array(let modes) = reply["modes"] else { return nil }
    for case .object(let fields) in modes where fields["id"] == .string(mode.rawValue) { return fields["customized"] }
    return nil
}

private struct ReplyFailure: Error {
    let reply: BridgeReply
}

@Suite @MainActor struct SettingsBridgeTests {
    @Test func readWithoutAFileGivesTheDefaults() throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(folders.bridge().0.reply(to: .read))

        #expect(reply["settings"] == defaultValues)
        #expect(reply["skillsFailure"] == .null)
    }

    @Test func readWithoutAFileWritesNone() throws {
        let folders = try Folders()
        defer { folders.remove() }

        _ = folders.bridge().0.reply(to: .read)

        #expect(!FileManager.default.fileExists(atPath: folders.settingsFile.path))
    }

    @Test func readGivesTheFilesValues() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write(#"{"version": 1, "links": false, "sizeLimit": 12000}"#, to: folders.settingsFile)

        let reply = try data(folders.bridge().0.reply(to: .read))

        #expect(reply["settings"] == values(["links": .bool(false), "sizeLimit": .number(12_000)]))
    }

    @Test func readOfABrokenFileFailsNamingTheKeyAndTheFile() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write(#"{"version": 1, "promptHook": "yes"}"#, to: folders.settingsFile)

        let reply = folders.bridge().0.reply(to: .read)

        #expect(reply == .failure(code: "settingsFailed", message: "Invalid promptHook in \(folders.settingsFile.path): expected true or false."))
    }

    @Test func readGivesTheLatestSkillsFailure() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, skills) = folders.bridge()
        try FileManager.default.removeItem(at: folders.bundled.appendingPathComponent("heres-links"))
        skills.install(links: true)

        let reply = try data(bridge.reply(to: .read))

        #expect(string(reply["skillsFailure"])?.contains(folders.bundled.appendingPathComponent("heres-links/SKILL.md").path) == true)
    }

    @Test func updateWritesTheChangeAndKeepsAnUnknownStoredKey() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write(#"{"version": 1, "pushNotices": true}"#, to: folders.settingsFile)

        let reply = try data(folders.bridge().0.reply(to: .update(["sizeLimit": .number(6_000)])))

        #expect(reply["settings"] == values(["sizeLimit": .number(6_000)]))
        #expect(try folders.storedSettings() == defaultFile.merging(["sizeLimit": .number(6_000), "pushNotices": .bool(true)]) { $1 })
    }

    @Test func updateWithoutLinksLeavesTheInstalledSkillsAsTheyWere() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, skills) = folders.bridge()
        skills.install(links: true)
        try folders.write("# Edited\n", to: folders.installed.appendingPathComponent("heres-links/SKILL.md"))

        _ = bridge.reply(to: .update(["sizeLimit": .number(6_000), "quotedLines": .bool(false)]))

        #expect(try folders.installedLinks() == "# Edited\n")
    }

    @Test func linksOffHidesTheInstalledLinksSkill() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, skills) = folders.bridge()
        skills.install(links: true)

        let reply = try data(bridge.reply(to: .update(["links": .bool(false)])))

        #expect(reply["settings"] == values(["links": .bool(false)]))
        #expect(try folders.storedSettings()["links"] == .bool(false))
        #expect(try folders.installedLinks() == hiddenLinksText)
    }

    @Test func linksOnAgainShowsTheInstalledLinksSkill() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, _) = folders.bridge()
        _ = bridge.reply(to: .update(["links": .bool(false)]))

        _ = bridge.reply(to: .update(["links": .bool(true)]))

        #expect(try folders.storedSettings()["links"] == .bool(true))
        #expect(try folders.installedLinks() == linksText)
    }

    @Test func aMissingBundledSkillIsInTheReplyWithTheSettingsStillWritten() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try FileManager.default.removeItem(at: folders.bundled.appendingPathComponent("heres-links"))
        let missing = folders.bundled.appendingPathComponent("heres-links/SKILL.md").path

        let reply = try data(folders.bridge().0.reply(to: .update(["links": .bool(false)])))

        #expect(string(reply["skillsFailure"])?.contains(missing) == true)
        #expect(try folders.storedSettings()["links"] == .bool(false))
    }

    @Test func updateOfABrokenFileFailsAndLeavesItAsItWas() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let broken = #"{"version": 2}"#
        try folders.write(broken, to: folders.settingsFile)

        let reply = folders.bridge().0.reply(to: .update(["links": .bool(false)]))

        #expect(reply == .failure(code: "settingsFailed", message: "Invalid version in \(folders.settingsFile.path): 2 isn't one this version of Heres reads."))
        #expect(try String(contentsOf: folders.settingsFile, encoding: .utf8) == broken)
    }

    @Test func resetWritesTheDefaultsAloneAndShowsTheLinksSkill() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, _) = folders.bridge()
        try folders.write(#"{"version": 1, "pushNotices": true, "sizeLimit": 12000}"#, to: folders.settingsFile)
        _ = bridge.reply(to: .update(["links": .bool(false)]))

        let reply = try data(bridge.reply(to: .reset))

        #expect(reply["settings"] == defaultValues)
        #expect(try folders.storedSettings() == defaultFile)
        #expect(try folders.installedLinks() == linksText)
    }

    @Test func resetReplacesAnUnreadableFile() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write("not json", to: folders.settingsFile)

        _ = folders.bridge().0.reply(to: .reset)

        #expect(try folders.storedSettings() == defaultFile)
    }

    @Test func agentStatusOffRemovesTheSessionsFolderAndEmptiesTheReplies() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record()
        let store = folders.store()
        store.refresh()

        _ = folders.bridge(agentStatus: store).0.reply(to: .update(["agentStatus": .bool(false)]))

        #expect(!FileManager.default.fileExists(atPath: folders.sessions.path))
        #expect(sessions(store).isEmpty)
    }

    @Test func aDockBadgeChangeRefreshesTheStatuses() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(state: .needsYou)
        let store = folders.store()
        store.refresh()

        _ = folders.bridge(agentStatus: store).0.reply(to: .update(["dockBadge": .bool(true)]))

        #expect(store.badgeLabel == "1")
    }

    @Test func aTaskDescriptionsChangeRefreshesTheStatuses() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.record(task: "Fix the lanes", fromPrompt: true)
        let store = folders.store()
        store.refresh()

        _ = folders.bridge(agentStatus: store).0.reply(to: .update(["taskDescriptions": .bool(true)]))

        #expect(tasks(store) == [.string("Fix the lanes")])
    }

    @Test func resetAppliesTheDefaultsToTheStatuses() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write(#"{"version": 1, "agentStatus": false}"#, to: folders.settingsFile)
        try folders.record()
        let store = folders.store()
        store.refresh()

        _ = folders.bridge(agentStatus: store).0.reply(to: .reset)

        #expect(sessions(store).count == 1)
    }

    @Test func modesWithoutAFileGiveNoDefaultMode() throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(folders.bridge().0.reply(to: .modes))

        #expect(reply["defaultMode"] == .null)
        #expect(customized(reply, .product) == .bool(false))
    }

    @Test func modesOfAnUnreadableFileFailNamingTheFile() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write("not json", to: folders.modesFile)

        let reply = folders.bridge().0.reply(to: .modes)

        #expect(reply == .failure(code: "modesFailed", message: "Invalid \(folders.modesFile.path): expected a JSON object."))
    }

    @Test func setDefaultModeStoresItAndRepliesWithTheModes() throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(folders.bridge().0.reply(to: .setDefaultMode(.product)))

        #expect(reply["defaultMode"] == .string("product"))
        #expect(try folders.storedModes() == ["version": .number(1), "defaultMode": .string("product")])
    }

    @Test func setToolsCustomizesTheMode() throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(folders.bridge().0.reply(to: .setTools(mode: .product, changes: ["switch": .bool(true)])))

        #expect(customized(reply, .product) == .bool(true))
        #expect(customized(reply, .engineering) == .bool(false))
    }

    @Test func resetToolsRemovesTheModesCustomizations() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (bridge, _) = folders.bridge()
        _ = bridge.reply(to: .setTools(mode: .product, changes: ["switch": .bool(true)]))

        let reply = try data(bridge.reply(to: .resetTools(.product)))

        #expect(customized(reply, .product) == .bool(false))
    }

    @Test func resetModesRewritesAnUnreadableFileEmpty() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write("not json", to: folders.modesFile)

        let reply = try data(folders.bridge().0.reply(to: .resetModes))

        #expect(reply["defaultMode"] == .null)
        #expect(try folders.storedModes() == ["version": .number(1)])
    }

    @Test(arguments: [
        SettingsRequest.setDefaultMode(.product), .setTools(mode: .product, changes: ["switch": .bool(true)]), .resetTools(.product),
    ])
    func aWriteToAnUnreadableFileFailsAndLeavesItAsItWas(request: SettingsRequest) throws {
        let folders = try Folders()
        defer { folders.remove() }
        let broken = #"{"version": 2}"#
        try folders.write(broken, to: folders.modesFile)

        let reply = folders.bridge().0.reply(to: request)

        #expect(reply == .failure(code: "modesFailed", message: "Invalid version in \(folders.modesFile.path): 2 isn't one this version of Heres reads."))
        #expect(try String(contentsOf: folders.modesFile, encoding: .utf8) == broken)
    }

    @Test func aModesWriteLeavesTheAgentSettingsAlone() throws {
        let folders = try Folders()
        defer { folders.remove() }

        _ = folders.bridge().0.reply(to: .setDefaultMode(.engineering))

        #expect(!FileManager.default.fileExists(atPath: folders.settingsFile.path))
    }

    @Test func anUnreadableModesFileLeavesTheAgentSettingsReadable() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write("not json", to: folders.modesFile)

        let reply = try data(folders.bridge().0.reply(to: .read))

        #expect(reply["settings"] == defaultValues)
    }

    @Test func setupFindsGitAndTheHelpers() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("git")

        let reply = try data(await folders.bridge().0.reply(to: .setup, window: nil))

        #expect(reply == [
            "git": .object(["state": .string("found"), "path": .string(folders.tools.appendingPathComponent("git").path)]),
            "location": .string("stable"), "helpers": .string(folders.app.appendingPathComponent("Contents/Helpers").path),
            "updates": .object(["automatic": .bool(true), "version": .string("0.5.0"), "eligibility": .string("canInstall")]),
            "claudeApp": .object(["state": .string("notInstalled")]),
            "cloud": .object(["message": .string(CloudSetup.message), "tokens": .number(150)]),
        ])
    }

    @Test(arguments: [(false, "Applications", "notInstalled"), (true, "Applications", "ready"), (true, "Downloads", "elsewhere")])
    func setupGivesTheClaudeAppsState(installed: Bool, folder: String, state: String) async throws {
        let folders = try Folders()
        defer { folders.remove() }
        var services = folders.services(claudeApp: installed ? claudeApp : nil)
        services.bundleURL = folders.root.appendingPathComponent("\(folder)/Heres.app", isDirectory: true)

        let reply = try data(await folders.bridge(setup: services).0.reply(to: .setup, window: nil))

        #expect(reply["claudeApp"] == .object(["state": .string(state)]))
    }

    @Test func addToClaudeAppOpensTheBundlesExtensionWithTheClaudeApp() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let opened = Opened()

        let reply = await folders.bridge(setup: folders.services(claudeApp: claudeApp, opened: opened)).0.reply(to: .addToClaudeApp, window: nil)

        #expect(reply == .success([:]))
        #expect(opened.files.map(\.file) == [folders.app.appendingPathComponent("Contents/Resources/Heres.mcpb", isDirectory: false)])
        #expect(opened.files.map(\.app) == [claudeApp])
    }

    @Test func addToClaudeAppWithoutTheClaudeAppOpensNothing() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let opened = Opened()

        let reply = await folders.bridge(setup: folders.services(opened: opened)).0.reply(to: .addToClaudeApp, window: nil)

        #expect(reply == .failure(code: "claudeAppMissing", message: "The Claude app isn't installed."))
        #expect(opened.files.isEmpty)
    }

    @Test func addToClaudeAppOutsideApplicationsOpensNothing() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let opened = Opened()
        var services = folders.services(claudeApp: claudeApp, opened: opened)
        services.bundleURL = folders.root.appendingPathComponent("Downloads/Heres.app", isDirectory: true)

        let reply = await folders.bridge(setup: services).0.reply(to: .addToClaudeApp, window: nil)

        #expect(reply == .failure(
            code: "notInApplications", message: "Move Heres to your Applications folder first: the Claude app runs Heres from there."))
        #expect(opened.files.isEmpty)
    }

    @Test func aFailedOpenCarriesItsMessage() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let opened = Opened()
        opened.failure = OpenFailure()

        let reply = await folders.bridge(setup: folders.services(claudeApp: claudeApp, opened: opened)).0.reply(to: .addToClaudeApp, window: nil)

        #expect(reply == .failure(
            code: "openFailed",
            message: "The Claude app couldn't open Heres' extension: The application “Claude” could not be launched because a miscellaneous error occurred."
        ))
    }

    @Test(arguments: [
        (Eligibility.canInstall, "canInstall"), (.homebrew, "homebrew"), (.unsigned, "unsigned"), (.location(.translocated), "translocated"),
        (.location(.readOnly), "readOnly"), (.notWritable, "notWritable"),
    ])
    func setupNamesTheUpdateEligibility(eligibility: Eligibility, name: String) async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let services = folders.services(updates: updateChecker(eligibility: eligibility).0)

        let reply = try data(await folders.bridge(setup: services).0.reply(to: .setup, window: nil))

        #expect(reply["updates"] == .object(["automatic": .bool(true), "version": .string("0.5.0"), "eligibility": .string(name)]))
    }

    @Test func setupGivesTheStoredUpdateSwitch() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (checker, defaults) = updateChecker()
        defaults.set(false, forKey: "checksForUpdates")

        let reply = try data(await folders.bridge(setup: folders.services(updates: checker)).0.reply(to: .setup, window: nil))

        #expect(reply["updates"] == .object(["automatic": .bool(false), "version": .string("0.5.0"), "eligibility": .string("canInstall")]))
    }

    @Test(arguments: [false, true])
    func setUpdateCheckWritesTheKeyAndRepliesWithTheSetup(on: Bool) async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let (checker, defaults) = updateChecker()
        defaults.set(!on, forKey: "checksForUpdates")

        let reply = try data(await folders.bridge(setup: folders.services(updates: checker)).0.reply(to: .setUpdateCheck(on), window: nil))

        #expect(defaults.object(forKey: "checksForUpdates") as? Bool == on)
        #expect(reply["updates"] == .object(["automatic": .bool(on), "version": .string("0.5.0"), "eligibility": .string("canInstall")]))
        #expect(reply["git"] == .object(["state": .string("missing"), "path": .null]))
    }

    @Test func checkForUpdatesRunsTheManualCheck() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let calls = Calls()

        let reply = await folders.bridge(setup: folders.services(checkForUpdates: { calls.count += 1 })).0.reply(to: .checkForUpdates, window: nil)

        #expect(reply == .success([:]))
        #expect(calls.count == 1)
    }

    @Test func setupWithoutGitIsMissing() async throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(await folders.bridge().0.reply(to: .setup, window: nil))

        #expect(reply["git"] == .object(["state": .string("missing"), "path": .null]))
    }

    @Test func setupWithoutGitAfterAnInstallRequestIsInstalling() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("xcode-select", "echo 'xcode-select: note: install requested for command line developer tools' >&2")
        let (bridge, _) = folders.bridge()

        #expect(try data(await bridge.reply(to: .installGitTools, window: nil)) == [:])
        let reply = try data(await bridge.reply(to: .setup, window: nil))

        #expect(reply["git"] == .object(["state": .string("installing"), "path": .null]))
    }

    @Test func aRefusedInstallRequestFailsWithItsOutput() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("xcode-select", "echo 'xcode-select: error: no install could be requested' >&2\nexit 1")

        let reply = await folders.bridge().0.reply(to: .installGitTools, window: nil)

        #expect(reply == .failure(code: "gitToolsFailed", message: "xcode-select: error: no install could be requested"))
    }

    @Test func claudeStatusWithoutClaudeIsNotFoundWithTheMessageToPaste() async throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(await folders.bridge().0.reply(to: .claudeStatus, window: nil))

        #expect(reply == [
            "state": .string("notFound"), "version": .null, "message": .null, "terminal": .string("claude plugin install heres --marketplace trenchrun/heres"),
            "pasteMessage": .string("/plugin marketplace add trenchrun/heres\n/plugin install heres@heres"),
        ])
    }

    @Test func claudeStatusGivesTheConnectedVersion() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("claude")
        let services = folders.services(runner: ScriptedRunner([(pluginList, listing(enabled: true, version: "0.5.0"))]))

        let reply = try data(await folders.bridge(setup: services).0.reply(to: .claudeStatus, window: nil))

        #expect(reply["state"] == .string("connected"))
        #expect(reply["version"] == .string("0.5.0"))
    }

    @Test func aFailedClaudeStatusCarriesTheMessage() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("claude")
        let services = folders.services(runner: ScriptedRunner([(pluginList, ClaudeRun(exitCode: 1, stdout: "", stderr: "Not logged in"))]))

        let reply = try data(await folders.bridge(setup: services).0.reply(to: .claudeStatus, window: nil))

        #expect(reply["state"] == .string("failed"))
        #expect(reply["message"] == .string("Not logged in"))
    }

    @Test func aCancelledConnectRunsNoInstall() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("claude")
        let runner = ScriptedRunner([
            (pluginList, ClaudeRun(exitCode: 0, stdout: "[]", stderr: "")), (marketplaceList, ClaudeRun(exitCode: 0, stdout: "[]", stderr: "")),
            (pluginList, ClaudeRun(exitCode: 0, stdout: "[]", stderr: "")),
        ])

        let reply = try data(await folders.bridge(setup: folders.services(runner: runner, confirm: false)).0.reply(to: .connectClaude, window: nil))

        #expect(reply["cancelled"] == .bool(true))
        #expect(string(reply["status"].flatMap { if case .object(let status) = $0 { status["state"] } else { nil } }) == "notConnected")
        #expect(await runner.runs == [pluginList, marketplaceList, pluginList])
    }

    @Test func aConfirmedConnectInstallsAndRepliesWithTheStatus() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("claude")
        let install = ["plugin", "install", "heres", "--marketplace", "trenchrun/heres", "--scope", "user", "--json"]
        let runner = ScriptedRunner([
            (pluginList, ClaudeRun(exitCode: 0, stdout: "[]", stderr: "")), (marketplaceList, ClaudeRun(exitCode: 0, stdout: "[]", stderr: "")),
            (install, ClaudeRun(exitCode: 0, stdout: #"{"command":"install","outcome":"ok","message":"Installed"}"#, stderr: "")),
            (pluginList, listing(enabled: true, version: "0.5.0")),
        ])

        let reply = try data(await folders.bridge(setup: folders.services(runner: runner, confirm: true)).0.reply(to: .connectClaude, window: nil))

        #expect(reply["cancelled"] == .bool(false))
        #expect(string(reply["status"].flatMap { if case .object(let status) = $0 { status["version"] } else { nil } }) == "0.5.0")
    }

    @Test func connectIsRefusedWhileTranslocated() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.tool("claude")
        let runner = ScriptedRunner([])
        var services = folders.services(runner: runner, confirm: true)
        services.bundleURL = URL(fileURLWithPath: "/private/var/folders/x/T/AppTranslocation/2F3A/d/Heres.app", isDirectory: true)

        let reply = await folders.bridge(setup: services).0.reply(to: .connectClaude, window: nil)

        #expect(reply == .failure(
            code: "cantConnectHere", message: "Heres is running from a place that won't stay. Quit Heres, drag it to Applications and open it from there."))
        #expect(await runner.runs == [])
    }

    @Test func connectWithoutClaudeIsRefused() async throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = await folders.bridge().0.reply(to: .connectClaude, window: nil)

        #expect(reply == .failure(code: "claudeNotFound", message: "Claude Code wasn't found at \(folders.tools.appendingPathComponent("claude").path)."))
    }

    @Test func copyTextPutsTheTextOnThePasteboard() async throws {
        let folders = try Folders()
        defer { folders.remove() }
        let services = folders.services()
        defer { services.pasteboard.releaseGlobally() }

        let reply = await folders.bridge(setup: services).0.reply(to: .copyText("claude plugin install heres"), window: nil)

        #expect(reply == .success([:]))
        #expect(services.pasteboard.string(forType: .string) == "claude plugin install heres")
    }

    @Test func settingsKindsAnswerAsBeforeThroughTheWindowsReply() async throws {
        let folders = try Folders()
        defer { folders.remove() }

        let reply = try data(await folders.bridge().0.reply(to: .read, window: nil))

        #expect(reply["settings"] == defaultValues)
    }
}
