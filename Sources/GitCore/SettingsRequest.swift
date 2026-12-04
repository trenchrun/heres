/// A request from the Settings page, decoded and validated from its payload.
public enum SettingsRequest: Sendable, Equatable {
    case read
    case update([String: JSONValue])
    case reset

    private static let toggles: Set = [
        "links", "promptHook", "quotedLines", "mcpPush", "mcpPlaceTools", "mcpSelectionTools", "mcpReviewTools", "mcpWorktreeTools", "agentStatus",
        "taskDescriptions", "dockBadge",
    ]

    /// Decodes a payload's kind and params; throws `invalidRequest` naming the field at fault.
    public static func decode(kind: String, params: [String: JSONValue]) throws(GitError) -> SettingsRequest {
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
        default: throw .invalidRequest(field: "kind", reason: "unknown kind \"\(kind)\"")
        }
    }

    private static func rejectParams(_ params: [String: JSONValue]) throws(GitError) {
        if let key = params.keys.min() { throw .invalidRequest(field: key, reason: "isn't a param this request takes") }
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
