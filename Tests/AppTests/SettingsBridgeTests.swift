import Foundation
import GitCore
import Testing
@testable import Heres

private let linksText = "---\nname: heres-links\ndescription: Cite history as links.\n---\n\n# Heres links\n"
private let hiddenLinksText = "---\nname: heres-links\ndescription: Cite history as links.\ndisable-model-invocation: true\n---\n\n# Heres links\n"
private let defaultValues: JSONValue = .object(["links": .bool(true), "promptHook": .bool(true), "sizeLimit": .number(25_000), "quotedLines": .bool(true)])
private let defaultFile: [String: JSONValue] = [
    "version": .number(1), "links": .bool(true), "promptHook": .bool(true), "sizeLimit": .number(25_000), "quotedLines": .bool(true),
]

private struct Folders {
    let root: URL
    var bundled: URL { root.appendingPathComponent("bundle/skills", isDirectory: true) }
    var support: URL { root.appendingPathComponent("support", isDirectory: true) }
    var installed: URL { support.appendingPathComponent("skills", isDirectory: true) }
    var settingsFile: URL { support.appendingPathComponent("settings.json", isDirectory: false) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-settings-\(UUID().uuidString)", isDirectory: true)
        try write("---\nname: heres\ndescription: Use Heres on request.\n---\n\n# Heres\n", to: bundled.appendingPathComponent("heres/SKILL.md"))
        try write(linksText, to: bundled.appendingPathComponent("heres-links/SKILL.md"))
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
    }

    @MainActor func bridge() -> (SettingsBridge, AgentSkills) {
        let skills = AgentSkills(bundled: bundled, folder: installed)
        return (SettingsBridge(fileURL: settingsFile, skills: skills), skills)
    }

    func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func storedSettings() throws -> [String: JSONValue] {
        try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: settingsFile))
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

        #expect(reply["settings"] == .object(["links": .bool(false), "promptHook": .bool(true), "sizeLimit": .number(12_000), "quotedLines": .bool(true)]))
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

        #expect(reply["settings"] == .object(["links": .bool(true), "promptHook": .bool(true), "sizeLimit": .number(6_000), "quotedLines": .bool(true)]))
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

        #expect(reply["settings"] == .object(["links": .bool(false), "promptHook": .bool(true), "sizeLimit": .number(25_000), "quotedLines": .bool(true)]))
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
}
