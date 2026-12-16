/// A request from the Settings page, decoded and validated from its payload.
public enum SettingsRequest: Sendable, Equatable {
    case read
    case update([String: JSONValue])
    case reset
    case modes
    case setDefaultMode(Mode)
    case setTools(mode: Mode, changes: [String: JSONValue])
    case resetTools(Mode)
    case resetModes
    case setup
    case claudeStatus
    case connectClaude
    case installGitTools
    case copyText(String)
    case openFolder
    case closeSetup
    case setUpdateCheck(Bool)
    case checkForUpdates
    case addToClaudeApp

    /// The most characters `copyText` takes.
    public static let copyTextLimit = 10_000

    private static let toggles: Set = [
        "links", "promptHook", "quotedLines", "mcpPush", "mcpPlaceTools", "mcpSelectionTools", "mcpReviewTools", "mcpWorktreeTools", "agentStatus",
        "taskDescriptions", "dockBadge",
    ]
    private static let setupKinds: [String: SettingsRequest] = [
        "setup": .setup, "claudeStatus": .claudeStatus, "connectClaude": .connectClaude, "installGitTools": .installGitTools,
        "openFolder": .openFolder, "closeSetup": .closeSetup, "checkForUpdates": .checkForUpdates, "addToClaudeApp": .addToClaudeApp,
    ]

    /// Decodes a payload's kind and params; throws `invalidRequest` naming the field at fault.
    public static func decode(kind: String, params: [String: JSONValue]) throws(GitError) -> SettingsRequest {
        if let request = setupKinds[kind] {
            try rejectParams(params)
            return request
        }
        switch kind {
        case "settings":
            try rejectParams(params)
            return .read
        case "setSettings":
            guard !params.isEmpty else { throw .invalidRequest(field: "params", reason: "expected one or more settings") }
            for (key, value) in params.sorted(by: { $0.key < $1.key }) {
                if toggles.contains(key) {
                    guard case .bool = value else { throw .invalidRequest(field: key, reason: "expected true or false") }
                } else if key == "sizeLimit" {
                    guard case .number(let number) = value, let limit = Int(exactly: number), AgentCosts.sizeLimits.contains(limit) else {
                        throw .invalidRequest(field: key, reason: AgentCosts.sizeLimitsExpected)
                    }
                } else {
                    throw .invalidRequest(field: key, reason: "isn't a setting Heres knows")
                }
            }
            return .update(params)
        case "resetSettings":
            try rejectParams(params)
            return .reset
        case "modes":
            try rejectParams(params)
            return .modes
        case "setDefaultMode":
            try rejectParams(params, except: ["mode"])
            return .setDefaultMode(try mode(params))
        case "setTools":
            try rejectParams(params, except: ["mode", "changes"])
            let mode = try mode(params)
            guard case .object(let changes) = params["changes"], !changes.isEmpty else {
                throw .invalidRequest(field: "changes", reason: "expected an object with one or more tools")
            }
            do {
                try ToolCatalog.validate(changes)
            } catch .invalidRequest(let key, let reason) {
                throw .invalidRequest(field: "changes.\(key)", reason: reason)
            }
            return .setTools(mode: mode, changes: changes)
        case "resetTools":
            try rejectParams(params, except: ["mode"])
            return .resetTools(try mode(params))
        case "resetModes":
            try rejectParams(params)
            return .resetModes
        case "copyText":
            try rejectParams(params, except: ["text"])
            guard case .string(let text) = params["text"], text.count <= copyTextLimit else {
                throw .invalidRequest(field: "text", reason: "expected a string of at most \(copyTextLimit) characters")
            }
            return .copyText(text)
        case "setUpdateCheck":
            try rejectParams(params, except: ["on"])
            guard case .bool(let on) = params["on"] else { throw .invalidRequest(field: "on", reason: "expected true or false") }
            return .setUpdateCheck(on)
        default: throw .invalidRequest(field: "kind", reason: "unknown kind \"\(kind)\"")
        }
    }

    private static func rejectParams(_ params: [String: JSONValue], except known: Set<String> = []) throws(GitError) {
        if let key = params.keys.filter({ !known.contains($0) }).min() { throw .invalidRequest(field: key, reason: "isn't a param this request takes") }
    }

    private static func mode(_ params: [String: JSONValue]) throws(GitError) -> Mode {
        guard case .string(let raw) = params["mode"], let mode = Mode(rawValue: raw) else { throw .invalidRequest(field: "mode", reason: Mode.expected) }
        return mode
    }
}

extension AgentSettings {
    /// The Settings page's reply data: the values, the costs it shows, and the latest skills failure or null.
    public func replyData(skillsFailure: String?) -> [String: JSONValue] {
        func number(_ value: Int) -> JSONValue { .number(Double(value)) }
        return [
            "settings": .object([
                "links": .bool(links), "promptHook": .bool(promptHook), "sizeLimit": number(sizeLimit), "quotedLines": .bool(quotedLines),
                "mcpPush": .bool(mcpPush), "mcpPlaceTools": .bool(mcpPlaceTools), "mcpSelectionTools": .bool(mcpSelectionTools),
                "mcpReviewTools": .bool(mcpReviewTools), "mcpWorktreeTools": .bool(mcpWorktreeTools), "agentStatus": .bool(agentStatus),
                "taskDescriptions": .bool(taskDescriptions), "dockBadge": .bool(dockBadge),
            ]),
            "costs": .object([
                "charactersPerToken": number(AgentCosts.charactersPerToken), "linksDescription": number(AgentCosts.linksDescription),
                "linksSkill": number(AgentCosts.linksSkill), "skillDescription": number(AgentCosts.skillDescription),
                "skillCore": number(AgentCosts.skillCore), "hookLimit": number(AgentCosts.hookLimit),
                "sizeLimits": .array(AgentCosts.sizeLimits.map(number)), "maxQuotedLines": number(AgentCosts.maxQuotedLines),
                "mcpInstructions": number(AgentCosts.mcpInstructions), "mcpToolGroup": number(AgentCosts.mcpToolGroup),
                "mcpNotice": number(AgentCosts.mcpNotice),
            ]),
            "skillsFailure": skillsFailure.map(JSONValue.string) ?? .null,
        ]
    }
}
