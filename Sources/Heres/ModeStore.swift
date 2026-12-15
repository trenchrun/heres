import Foundation
import GitCore

/// Keeps the modes file: the repositories' modes and tools, and the pages' modes requests, written through `ModeSettings`.
@MainActor
final class ModeStore {
    private let fileURL: URL
    // nil while the file can't be read
    private var settings: ModeSettings?
    /// Runs after each change the store writes.
    var onChange: (() -> Void)?
    /// The read failure's message, nil while the file reads.
    private(set) var failure: String?

    init(fileURL: URL) {
        self.fileURL = fileURL
        read()
    }

    /// Whether launch asks for a mode: the file reads and holds no default.
    var needsModeChoice: Bool {
        settings.map { $0.defaultMode == nil } ?? false
    }

    private func read() {
        do throws(GitError) {
            settings = try ModeSettings.read(from: fileURL)
            failure = nil
        } catch {
            settings = nil
            failure = Self.message(error)
        }
    }

    // a failed write reads the file again, so that the store shows what the file holds
    private func write(_ change: (URL) throws(GitError) -> ModeSettings) throws(GitError) {
        do throws(GitError) {
            settings = try change(fileURL)
            failure = nil
        } catch {
            read()
            throw error
        }
        onChange?()
    }

    private static func message(_ error: GitError) -> String {
        guard case .failure(_, let message) = BridgeReply(error) else { return "\(error)" }
        return message
    }
}

extension ModeStore {
    /// The repository's mode and whether it's its own; Engineering while the file can't be read.
    func mode(ofRepository key: RepoKey) -> (mode: Mode, own: Bool) {
        settings?.mode(ofRepository: key.path) ?? (.engineering, false)
    }

    /// The default mode's tools; Engineering's while none is chosen or the file can't be read.
    var defaultTools: ResolvedTools {
        guard let settings else { return ToolCatalog.defaults(.engineering) }
        return settings.resolved(settings.defaultMode ?? .engineering)
    }

    /// The repository's tools; Engineering's defaults while the file can't be read.
    func tools(forRepository key: RepoKey) -> ResolvedTools {
        guard let settings else { return ToolCatalog.defaults(.engineering) }
        return settings.resolved(settings.mode(ofRepository: key.path).mode)
    }

    /// The window page's `mode` reply for the repository.
    func windowReply(forRepository key: RepoKey) -> [String: JSONValue] {
        settings?.windowReply(commonDir: key.path) ?? ModeSettings.windowReply(failure: failure ?? "")
    }

    func setRepositoryMode(_ mode: Mode, forRepository key: RepoKey) throws(GitError) {
        try write { url throws(GitError) in try ModeSettings.setRepositoryMode(mode, commonDir: key.path, in: url) }
    }

    /// Sets a switch in the repository's mode and tells the windows.
    func setTool(_ tool: String, on: Bool, forRepository key: RepoKey) throws(GitError) {
        let mode = mode(ofRepository: key).mode
        try write { url throws(GitError) in try ModeSettings.setTools([tool: .bool(on)], mode: mode, in: url) }
    }

    /// Answers a Settings page modes request.
    func reply(to request: SettingsRequest) -> BridgeReply {
        do throws(GitError) {
            switch request {
            case .modes:
                if let failure { return .failure(code: "modesFailed", message: failure) }
            case .setDefaultMode(let mode):
                try write { url throws(GitError) in try ModeSettings.setDefaultMode(mode, in: url) }
            case .setTools(let mode, let changes):
                try write { url throws(GitError) in try ModeSettings.setTools(changes, mode: mode, in: url) }
            case .resetTools(let mode):
                try write { url throws(GitError) in try ModeSettings.resetTools(mode, in: url) }
            case .resetModes:
                try write { url throws(GitError) in try ModeSettings.resetAll(url) }
            case .read, .update, .reset, .setup, .claudeStatus, .connectClaude, .installGitTools, .copyText, .openFolder, .closeSetup, .setUpdateCheck,
                 .checkForUpdates, .addToClaudeApp:
                return BridgeReply(GitError.invalidRequest(field: "kind", reason: "isn't a modes request"))
            }
        } catch {
            return .failure(code: "modesFailed", message: Self.message(error))
        }
        return .success(settings?.settingsReply() ?? [:])
    }
}
