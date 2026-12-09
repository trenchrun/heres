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

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-settings-\(UUID().uuidString)", isDirectory: true)
        try write("---\nname: heres\ndescription: Use Heres on request.\n---\n\n# Heres\n", to: bundled.appendingPathComponent("heres/SKILL.md"))
        try write(linksText, to: bundled.appendingPathComponent("heres-links/SKILL.md"))
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    }

    @MainActor func bridge(agentStatus: AgentStatusStore? = nil) -> (SettingsBridge, AgentSkills) {
        let skills = AgentSkills(bundled: bundled, folder: installed)
        let modes = ModeStore(fileURL: modesFile)
        return (SettingsBridge(fileURL: settingsFile, skills: skills, agentStatus: agentStatus ?? store(), modes: modes), skills)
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
}
