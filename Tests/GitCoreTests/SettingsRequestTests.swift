import Testing
import GitCore

private func invalidField(_ error: any Error) -> String? {
    guard case GitError.invalidRequest(field: let field, reason: _) = error else { return nil }
    return field
}

private func reply(_ data: [String: JSONValue], _ key: String) -> [String: JSONValue]? {
    guard case .object(let object) = data[key] else { return nil }
    return object
}

@Suite struct SettingsRequestTests {
    @Test func settingsDecodesAsRead() throws {
        #expect(try SettingsRequest.decode(kind: "settings", params: [:]) == .read)
    }

    @Test func setSettingsDecodesItsChanges() throws {
        let params: [String: JSONValue] = ["links": .bool(false), "promptHook": .bool(true), "quotedLines": .bool(false), "sizeLimit": .number(6_000)]

        #expect(try SettingsRequest.decode(kind: "setSettings", params: params) == .update(params))
    }

    @Test func setSettingsDecodesTheMCPServersSwitches() throws {
        let params: [String: JSONValue] = [
            "mcpPush": .bool(false), "mcpPlaceTools": .bool(true), "mcpSelectionTools": .bool(false), "mcpReviewTools": .bool(true),
            "mcpWorktreeTools": .bool(false),
        ]

        #expect(try SettingsRequest.decode(kind: "setSettings", params: params) == .update(params))
    }

    @Test func setSettingsDecodesTheAgentStatusSwitches() throws {
        let params: [String: JSONValue] = ["agentStatus": .bool(false), "taskDescriptions": .bool(true), "dockBadge": .bool(true)]

        #expect(try SettingsRequest.decode(kind: "setSettings", params: params) == .update(params))
    }

    @Test func resetSettingsDecodesAsReset() throws {
        #expect(try SettingsRequest.decode(kind: "resetSettings", params: [:]) == .reset)
    }

    @Test func modesDecodes() throws {
        #expect(try SettingsRequest.decode(kind: "modes", params: [:]) == .modes)
    }

    @Test(arguments: Mode.allCases)
    func setDefaultModeDecodesItsMode(mode: Mode) throws {
        #expect(try SettingsRequest.decode(kind: "setDefaultMode", params: ["mode": .string(mode.rawValue)]) == .setDefaultMode(mode))
    }

    @Test func setToolsDecodesItsModeAndChanges() throws {
        let changes: [String: JSONValue] = ["history": .string("laneGraph"), "notes": .bool(false), "switch": .bool(true)]

        let request = try SettingsRequest.decode(kind: "setTools", params: ["mode": .string("product"), "changes": .object(changes)])

        #expect(request == .setTools(mode: .product, changes: changes))
    }

    @Test(arguments: Mode.allCases)
    func resetToolsDecodesItsMode(mode: Mode) throws {
        #expect(try SettingsRequest.decode(kind: "resetTools", params: ["mode": .string(mode.rawValue)]) == .resetTools(mode))
    }

    @Test func resetModesDecodes() throws {
        #expect(try SettingsRequest.decode(kind: "resetModes", params: [:]) == .resetModes)
    }

    @Test(arguments: [
        ("modes", ["mode": .string("product")], "mode"),
        ("setDefaultMode", [:], "mode"),
        ("setDefaultMode", ["mode": .string("design")], "mode"),
        ("setDefaultMode", ["mode": .bool(true)], "mode"),
        ("setDefaultMode", ["mode": .string("product"), "repo": .string("/a")], "repo"),
        ("setTools", ["changes": .object(["notes": .bool(false)])], "mode"),
        ("setTools", ["mode": .string("design"), "changes": .object(["notes": .bool(false)])], "mode"),
        ("setTools", ["mode": .string("product")], "changes"),
        ("setTools", ["mode": .string("product"), "changes": .object([:])], "changes"),
        ("setTools", ["mode": .string("product"), "changes": .array([])], "changes"),
        ("setTools", ["mode": .string("product"), "changes": .object(["timeline": .bool(true)])], "changes.timeline"),
        ("setTools", ["mode": .string("product"), "changes": .object(["notes": .string("off")])], "changes.notes"),
        ("setTools", ["mode": .string("product"), "changes": .object(["history": .string("filmstrip")])], "changes.history"),
        ("setTools", ["mode": .string("product"), "changes": .object(["notes": .bool(false)]), "all": .bool(true)], "all"),
        ("resetTools", [:], "mode"),
        ("resetTools", ["mode": .string("design")], "mode"),
        ("resetModes", ["mode": .string("product")], "mode"),
    ] as [(String, [String: JSONValue], String)])
    func anInvalidModesRequestThrowsNamingItsField(kind: String, params: [String: JSONValue], field: String) {
        #expect { try SettingsRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        ("setSettings", [:], "params"),
        ("setSettings", ["theme": .string("dark")], "theme"),
        ("setSettings", ["links": .string("no")], "links"),
        ("setSettings", ["promptHook": .null], "promptHook"),
        ("setSettings", ["mcpPush": .string("off")], "mcpPush"),
        ("setSettings", ["mcpReviewTools": .number(0)], "mcpReviewTools"),
        ("setSettings", ["mcpWorktreeTools": .string("on")], "mcpWorktreeTools"),
        ("setSettings", ["agentStatus": .string("on")], "agentStatus"),
        ("setSettings", ["taskDescriptions": .number(1)], "taskDescriptions"),
        ("setSettings", ["dockBadge": .null], "dockBadge"),
        ("setSettings", ["sizeLimit": .number(7)], "sizeLimit"),
        ("setSettings", ["sizeLimit": .string("6000")], "sizeLimit"),
        ("settings", ["links": .bool(true)], "links"),
        ("resetSettings", ["links": .bool(true)], "links"),
        ("prefs", [:], "kind"),
    ] as [(String, [String: JSONValue], String)])
    func anInvalidRequestThrowsNamingItsField(kind: String, params: [String: JSONValue], field: String) {
        #expect { try SettingsRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test(arguments: [
        ("setup", SettingsRequest.setup), ("claudeStatus", .claudeStatus), ("connectClaude", .connectClaude), ("installGitTools", .installGitTools),
        ("openFolder", .openFolder), ("closeSetup", .closeSetup), ("checkForUpdates", .checkForUpdates), ("addToClaudeApp", .addToClaudeApp),
    ])
    func aSetupKindWithoutParamsDecodes(kind: String, request: SettingsRequest) throws {
        #expect(try SettingsRequest.decode(kind: kind, params: [:]) == request)
    }

    @Test func copyTextDecodesItsText() throws {
        let text = "claude plugin install heres"

        #expect(try SettingsRequest.decode(kind: "copyText", params: ["text": .string(text)]) == .copyText(text))
    }

    @Test(arguments: [true, false])
    func setUpdateCheckDecodesItsSwitch(on: Bool) throws {
        #expect(try SettingsRequest.decode(kind: "setUpdateCheck", params: ["on": .bool(on)]) == .setUpdateCheck(on))
    }

    @Test func copyTextTakesTenThousandCharacters() throws {
        let text = String(repeating: "é", count: 10_000)

        #expect(try SettingsRequest.decode(kind: "copyText", params: ["text": .string(text)]) == .copyText(text))
    }

    @Test(arguments: [
        ("setup", ["all": .bool(true)], "all"),
        ("claudeStatus", ["refresh": .bool(true)], "refresh"),
        ("connectClaude", ["scope": .string("project")], "scope"),
        ("installGitTools", ["force": .bool(true)], "force"),
        ("openFolder", ["path": .string("/a")], "path"),
        ("closeSetup", ["window": .number(1)], "window"),
        ("copyText", [:], "text"),
        ("copyText", ["text": .number(1)], "text"),
        ("copyText", ["text": .string(String(repeating: "a", count: 10_001))], "text"),
        ("copyText", ["text": .string("a"), "type": .string("rtf")], "type"),
        ("setUpdateCheck", [:], "on"),
        ("setUpdateCheck", ["on": .string("true")], "on"),
        ("setUpdateCheck", ["on": .number(1)], "on"),
        ("setUpdateCheck", ["on": .bool(true), "now": .bool(true)], "now"),
        ("checkForUpdates", ["automatic": .bool(false)], "automatic"),
        ("addToClaudeApp", ["app": .string("/Applications/Claude.app")], "app"),
    ] as [(String, [String: JSONValue], String)])
    func anInvalidSetupRequestThrowsNamingItsField(kind: String, params: [String: JSONValue], field: String) {
        #expect { try SettingsRequest.decode(kind: kind, params: params) } throws: { invalidField($0) == field }
    }

    @Test func theReplyHoldsTheValues() {
        var settings = AgentSettings.defaults
        settings.links = false
        settings.sizeLimit = 12_000

        let values = reply(settings.replyData(skillsFailure: nil), "settings")

        #expect(values == [
            "links": .bool(false), "promptHook": .bool(true), "sizeLimit": .number(12_000), "quotedLines": .bool(true), "mcpPush": .bool(true),
            "mcpPlaceTools": .bool(true), "mcpSelectionTools": .bool(true), "mcpReviewTools": .bool(true), "mcpWorktreeTools": .bool(true),
            "agentStatus": .bool(true), "taskDescriptions": .bool(false), "dockBadge": .bool(false),
        ])
    }

    @Test func theReplyHoldsTheAgentStatusSwitches() {
        var settings = AgentSettings.defaults
        settings.agentStatus = false
        settings.taskDescriptions = true

        let values = reply(settings.replyData(skillsFailure: nil), "settings")

        #expect([values?["agentStatus"], values?["taskDescriptions"], values?["dockBadge"]] == [.bool(false), .bool(true), .bool(false)])
    }

    @Test func theReplyHoldsTheMCPServersSwitches() {
        var settings = AgentSettings.defaults
        settings.mcpPush = false
        settings.mcpSelectionTools = false
        settings.mcpWorktreeTools = false

        let values = reply(settings.replyData(skillsFailure: nil), "settings")

        #expect([values?["mcpPush"], values?["mcpPlaceTools"], values?["mcpSelectionTools"], values?["mcpReviewTools"], values?["mcpWorktreeTools"]] == [
            .bool(false), .bool(true), .bool(false), .bool(true), .bool(false),
        ])
    }

    @Test func theReplyHoldsEveryCostFromAgentCosts() {
        let costs = reply(AgentSettings.defaults.replyData(skillsFailure: nil), "costs")

        #expect(costs == [
            "charactersPerToken": .number(4), "linksDescription": .number(300), "linksSkill": .number(2_000), "skillDescription": .number(500),
            "skillCore": .number(4_000), "hookLimit": .number(9_000), "sizeLimits": .array([.number(25_000), .number(12_000), .number(6_000)]),
            "maxQuotedLines": .number(400), "mcpInstructions": .number(2_000), "mcpToolGroup": .number(7_000), "mcpNotice": .number(400),
        ])
    }

    @Test func theReplysSkillsFailureIsNullWithoutOne() {
        #expect(AgentSettings.defaults.replyData(skillsFailure: nil)["skillsFailure"] == .null)
    }

    @Test func theReplysSkillsFailureIsTheMessage() {
        let message = "Heres couldn't write its skills."

        #expect(AgentSettings.defaults.replyData(skillsFailure: message)["skillsFailure"] == .string(message))
    }
}
