import Foundation
import Testing
import GitCore

private func withSettingsFile(_ contents: String?, _ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-settings-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("settings.json")
    if let contents { try Data(contents.utf8).write(to: url) }
    try body(url)
}

private func stored(_ url: URL) throws -> [String: JSONValue] {
    try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
}

private func settings(
    links: Bool = true, promptHook: Bool = true, sizeLimit: Int = 25_000, quotedLines: Bool = true, mcpPush: Bool = true, mcpPlaceTools: Bool = true,
    mcpSelectionTools: Bool = true, mcpReviewTools: Bool = true, mcpWorktreeTools: Bool = true, agentStatus: Bool = true,
    taskDescriptions: Bool = false, dockBadge: Bool = false
) -> AgentSettings {
    var settings = AgentSettings.defaults
    settings.links = links
    settings.promptHook = promptHook
    settings.sizeLimit = sizeLimit
    settings.quotedLines = quotedLines
    settings.mcpPush = mcpPush
    settings.mcpPlaceTools = mcpPlaceTools
    settings.mcpSelectionTools = mcpSelectionTools
    settings.mcpReviewTools = mcpReviewTools
    settings.mcpWorktreeTools = mcpWorktreeTools
    settings.agentStatus = agentStatus
    settings.taskDescriptions = taskDescriptions
    settings.dockBadge = dockBadge
    return settings
}

@Suite struct AgentSettingsTests {
    @Test func theFileIsSettingsJSONBesideTheStateFile() {
        let url = AgentSettings.fileURL(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(url == URL(fileURLWithPath: "/tmp/heres/settings.json"))
    }

    @Test func aMissingFileReadsAsNil() throws {
        try withSettingsFile(nil) { url in
            let read = try AgentSettings.read(from: url)

            #expect(read == nil)
        }
    }

    @Test func theMCPServersSwitchesAreOnByDefault() {
        let defaults = AgentSettings.defaults

        #expect([defaults.mcpPush, defaults.mcpPlaceTools, defaults.mcpSelectionTools, defaults.mcpReviewTools, defaults.mcpWorktreeTools]
            == [true, true, true, true, true])
    }

    @Test func aFileWrittenBeforeTheWorktreeSwitchReadsWithItOn() throws {
        let older = #"{"version":1,"links":false,"promptHook":true,"sizeLimit":25000,"quotedLines":true,"mcpPush":true,"mcpPlaceTools":true,"#
            + #""mcpSelectionTools":true,"mcpReviewTools":false}"#
        try withSettingsFile(older) { url in
            let read = try AgentSettings.read(from: url)

            #expect(read == settings(links: false, mcpReviewTools: false, mcpWorktreeTools: true))
        }
    }

    @Test func agentStatusIsOnAndTaskDescriptionsAndTheDockBadgeAreOffByDefault() {
        let defaults = AgentSettings.defaults

        #expect([defaults.agentStatus, defaults.taskDescriptions, defaults.dockBadge] == [true, false, false])
    }

    @Test func aFileWithOnlyItsVersionReadsAsTheDefaults() throws {
        try withSettingsFile(#"{"version":1}"#) { url in
            let read = try AgentSettings.read(from: url)

            #expect(read == .defaults)
        }
    }

    @Test(arguments: [
        (#"{"version":1,"links":false}"#, settings(links: false)),
        (#"{"version":1,"promptHook":false}"#, settings(promptHook: false)),
        (#"{"version":1,"sizeLimit":12000}"#, settings(sizeLimit: 12_000)),
        (#"{"version":1,"sizeLimit":6000}"#, settings(sizeLimit: 6_000)),
        (#"{"version":1,"quotedLines":false}"#, settings(quotedLines: false)),
        (#"{"version":1,"mcpPush":false}"#, settings(mcpPush: false)),
        (#"{"version":1,"mcpPlaceTools":false}"#, settings(mcpPlaceTools: false)),
        (#"{"version":1,"mcpSelectionTools":false}"#, settings(mcpSelectionTools: false)),
        (#"{"version":1,"mcpReviewTools":false}"#, settings(mcpReviewTools: false)),
        (#"{"version":1,"mcpWorktreeTools":false}"#, settings(mcpWorktreeTools: false)),
        (#"{"version":1,"agentStatus":false}"#, settings(agentStatus: false)),
        (#"{"version":1,"taskDescriptions":true}"#, settings(taskDescriptions: true)),
        (#"{"version":1,"dockBadge":true}"#, settings(dockBadge: true)),
    ])
    func eachKeyOverridesItsDefault(text: String, expected: AgentSettings) throws {
        try withSettingsFile(text) { url in
            let read = try AgentSettings.read(from: url)

            #expect(read == expected)
        }
    }

    @Test func anUnknownKeyIsIgnored() throws {
        try withSettingsFile(#"{"version":1,"pushNotices":false,"sizeLimit":6000}"#) { url in
            let read = try AgentSettings.read(from: url)

            #expect(read == settings(sizeLimit: 6_000))
        }
    }

    @Test(arguments: [
        ("not json", nil, "expected a JSON object"),
        ("[]", nil, "expected a JSON object"),
        (#"{"links":true}"#, "version", "is missing"),
        (#"{"version":2}"#, "version", "2 isn't one this version of Heres reads"),
        (#"{"version":"1"}"#, "version", "expected a whole number"),
        (#"{"version":1,"links":"yes"}"#, "links", "expected true or false"),
        (#"{"version":1,"promptHook":1}"#, "promptHook", "expected true or false"),
        (#"{"version":1,"quotedLines":null}"#, "quotedLines", "expected true or false"),
        (#"{"version":1,"mcpPush":"off"}"#, "mcpPush", "expected true or false"),
        (#"{"version":1,"mcpPlaceTools":0}"#, "mcpPlaceTools", "expected true or false"),
        (#"{"version":1,"mcpSelectionTools":null}"#, "mcpSelectionTools", "expected true or false"),
        (#"{"version":1,"mcpReviewTools":[]}"#, "mcpReviewTools", "expected true or false"),
        (#"{"version":1,"mcpWorktreeTools":"on"}"#, "mcpWorktreeTools", "expected true or false"),
        (#"{"version":1,"agentStatus":"on"}"#, "agentStatus", "expected true or false"),
        (#"{"version":1,"taskDescriptions":1}"#, "taskDescriptions", "expected true or false"),
        (#"{"version":1,"dockBadge":null}"#, "dockBadge", "expected true or false"),
        (#"{"version":1,"sizeLimit":"6000"}"#, "sizeLimit", "expected a whole number"),
        (#"{"version":1,"sizeLimit":6000.5}"#, "sizeLimit", "expected a whole number"),
        (#"{"version":1,"sizeLimit":7}"#, "sizeLimit", "expected 25000, 12000 or 6000"),
    ] as [(String, String?, String)])
    func anInvalidFileIsAnErrorNamingTheKeyAndTheFile(text: String, key: String?, reason: String) throws {
        try withSettingsFile(text) { url in
            let field = key.map { "\($0) in \(url.path)" } ?? url.path

            #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try AgentSettings.read(from: url) }
        }
    }

    @Test func writingCreatesTheFolderAndWritesEveryKey() throws {
        try withSettingsFile(nil) { url in
            let nested = url.deletingLastPathComponent().appendingPathComponent("missing/settings.json")

            let written = try AgentSettings.write(["sizeLimit": .number(12_000)], to: nested)

            #expect(written == settings(sizeLimit: 12_000))
            #expect(try String(contentsOf: nested, encoding: .utf8) == #"{"agentStatus":true,"dockBadge":false,"links":true,"mcpPlaceTools":true,"#
                + #""mcpPush":true,"mcpReviewTools":true,"mcpSelectionTools":true,"mcpWorktreeTools":true,"promptHook":true,"quotedLines":true,"#
                + #""sizeLimit":12000,"taskDescriptions":false,"version":1}"#)
        }
    }

    @Test func writingMergesOneKeyKeepingTheOthersAndAnUnknownStoredKey() throws {
        try withSettingsFile(#"{"version":1,"links":false,"sizeLimit":6000,"pushNotices":{"on":true}}"#) { url in
            let written = try AgentSettings.write(["quotedLines": .bool(false)], to: url)

            #expect(written == settings(links: false, sizeLimit: 6_000, quotedLines: false))
            #expect(try stored(url) == [
                "version": .number(1), "links": .bool(false), "promptHook": .bool(true), "sizeLimit": .number(6_000), "quotedLines": .bool(false),
                "mcpPush": .bool(true), "mcpPlaceTools": .bool(true), "mcpSelectionTools": .bool(true), "mcpReviewTools": .bool(true),
                "mcpWorktreeTools": .bool(true), "agentStatus": .bool(true), "taskDescriptions": .bool(false), "dockBadge": .bool(false),
                "pushNotices": .object(["on": .bool(true)]),
            ])
            #expect(try AgentSettings.read(from: url) == written)
        }
    }

    @Test(arguments: [
        (["agentStatus": JSONValue.bool(false)], settings(agentStatus: false)),
        (["taskDescriptions": .bool(true)], settings(taskDescriptions: true)),
        (["dockBadge": .bool(true)], settings(dockBadge: true)),
    ])
    func eachAgentStatusSwitchIsWrittenAndReadBack(changes: [String: JSONValue], expected: AgentSettings) throws {
        try withSettingsFile(#"{"version":1}"#) { url in
            let written = try AgentSettings.write(changes, to: url)

            #expect(written == expected)
            #expect(try AgentSettings.read(from: url) == expected)
        }
    }

    @Test(arguments: ["mcpPush", "mcpPlaceTools", "mcpSelectionTools", "mcpReviewTools", "mcpWorktreeTools"])
    func eachMCPSwitchIsWrittenAndReadBack(key: String) throws {
        try withSettingsFile(#"{"version":1}"#) { url in
            let written = try AgentSettings.write([key: .bool(false)], to: url)

            let expected = settings(
                mcpPush: key != "mcpPush", mcpPlaceTools: key != "mcpPlaceTools", mcpSelectionTools: key != "mcpSelectionTools",
                mcpReviewTools: key != "mcpReviewTools", mcpWorktreeTools: key != "mcpWorktreeTools")
            #expect(written == expected)
            #expect(try AgentSettings.read(from: url) == expected)
        }
    }

    @Test func writingTheWorktreeSwitchKeepsAnUnknownStoredKey() throws {
        try withSettingsFile(#"{"version":1,"pushNotices":false}"#) { url in
            try AgentSettings.write(["mcpWorktreeTools": .bool(false)], to: url)

            let values = try stored(url)
            #expect(values["mcpWorktreeTools"] == .bool(false) && values["pushNotices"] == .bool(false))
        }
    }

    @Test(arguments: [
        (["pushNotices": JSONValue.bool(false)], "pushNotices", "isn't a setting Heres knows"),
        (["version": .number(1)], "version", "isn't a setting Heres knows"),
        (["sizeLimit": .number(7)], "sizeLimit", "expected 25000, 12000 or 6000"),
        (["links": .string("off")], "links", "expected true or false"),
    ])
    func anInvalidChangeThrowsAndLeavesTheFileUnchanged(changes: [String: JSONValue], key: String, reason: String) throws {
        let original = #"{"version":1,"links":false,"extra":"kept"}"#
        try withSettingsFile(original) { url in
            #expect(throws: GitError.invalidRequest(field: "\(key) in \(url.path)", reason: reason)) { try AgentSettings.write(changes, to: url) }

            let contents = try String(contentsOf: url, encoding: .utf8)
            #expect(contents == original)
        }
    }

    @Test func aChangeToAnInvalidStoredKeyFixesIt() throws {
        try withSettingsFile(#"{"version":1,"sizeLimit":7}"#) { url in
            let written = try AgentSettings.write(["sizeLimit": .number(6_000)], to: url)

            #expect(written == settings(sizeLimit: 6_000))
            #expect(try AgentSettings.read(from: url) == written)
        }
    }

    @Test func anInvalidStoredKeyLeftUnchangedMakesWritingThrow() throws {
        try withSettingsFile(#"{"version":1,"sizeLimit":7}"#) { url in
            #expect(throws: GitError.invalidRequest(field: "sizeLimit in \(url.path)", reason: "expected 25000, 12000 or 6000")) {
                try AgentSettings.write(["links": .bool(false)], to: url)
            }
        }
    }

    @Test func aStoredFileThatIsntAnObjectMakesWritingThrowAndResetReplaceIt() throws {
        try withSettingsFile("[1, 2]") { url in
            #expect(throws: GitError.invalidRequest(field: url.path, reason: "expected a JSON object")) {
                try AgentSettings.write(["links": .bool(false)], to: url)
            }

            let reset = try AgentSettings.reset(url)

            #expect(reset == .defaults)
            #expect(try AgentSettings.read(from: url) == .defaults)
        }
    }

    @Test func resetWritesTheDefaultsAloneDroppingUnknownKeys() throws {
        try withSettingsFile(#"{"version":1,"links":false,"pushNotices":false}"#) { url in
            try AgentSettings.reset(url)

            #expect(try String(contentsOf: url, encoding: .utf8) == #"{"agentStatus":true,"dockBadge":false,"links":true,"mcpPlaceTools":true,"#
                + #""mcpPush":true,"mcpReviewTools":true,"mcpSelectionTools":true,"mcpWorktreeTools":true,"promptHook":true,"quotedLines":true,"#
                + #""sizeLimit":25000,"taskDescriptions":false,"version":1}"#)
        }
    }
}
