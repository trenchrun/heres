import Foundation
import GitCore
import WebKit

/// Answers the Settings page's requests: reads and writes the agent settings file, applying its changes to the skills and agent statuses, and the modes.
@MainActor
final class SettingsBridge: NSObject, WKScriptMessageHandlerWithReply {
    private static let agentStatusKeys: Set = ["agentStatus", "taskDescriptions", "dockBadge"]

    private let fileURL: URL
    private let skills: AgentSkills
    private let agentStatus: AgentStatusStore
    private let modes: ModeStore

    init(fileURL: URL, skills: AgentSkills, agentStatus: AgentStatusStore, modes: ModeStore) {
        self.fileURL = fileURL
        self.skills = skills
        self.agentStatus = agentStatus
        self.modes = modes
    }

    func userContentController(
        _ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
        replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void
    ) {
        let reply: BridgeReply
        do throws(GitError) {
            reply = self.reply(to: try Self.decode(message.body))
        } catch {
            reply = BridgeReply(error)
        }
        replyHandler(Bridge.foundationObject(reply.json), nil)
    }

    /// The reply to one decoded request.
    func reply(to request: SettingsRequest) -> BridgeReply {
        let settings: AgentSettings
        do throws(GitError) {
            switch request {
            case .read:
                settings = try AgentSettings.read(from: fileURL) ?? .defaults
            case .update(let changes):
                settings = try AgentSettings.write(changes, to: fileURL)
                if changes["links"] != nil { skills.install(links: settings.links) }
                if changes["agentStatus"] != nil, !settings.agentStatus { agentStatus.removeRecords() }
                if !Self.agentStatusKeys.isDisjoint(with: changes.keys) { agentStatus.refresh() }
            case .reset:
                settings = try AgentSettings.reset(fileURL)
                skills.install(links: settings.links)
                agentStatus.refresh()
            case .modes, .setDefaultMode, .setTools, .resetTools, .resetModes:
                return modes.reply(to: request)
            }
        } catch {
            var message = "\(error)"
            if case .failure(_, let text) = BridgeReply(error) { message = text }
            return .failure(code: "settingsFailed", message: message)
        }
        return .success(settings.replyData(skillsFailure: skills.failure))
    }

    private static func decode(_ body: Any) throws(GitError) -> SettingsRequest {
        guard let body = body as? [String: Any], let kind = body["kind"] as? String else {
            throw .invalidRequest(field: "kind", reason: "expected a string")
        }
        guard let params = body["params"] as? [String: Any], JSONSerialization.isValidJSONObject(params),
              let data = try? JSONSerialization.data(withJSONObject: params),
              let values = try? JSONDecoder().decode([String: JSONValue].self, from: data)
        else {
            throw .invalidRequest(field: "params", reason: "expected a JSON object")
        }
        return try SettingsRequest.decode(kind: kind, params: values)
    }
}
