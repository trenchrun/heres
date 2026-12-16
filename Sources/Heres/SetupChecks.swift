import Foundation

/// Why the setup assistant opens: a first launch, a mode to choose, missing git, or the menu.
enum SetupReason: String, Sendable {
    case first, mode, git, menu

    /// The reason to open it at launch, or nil: first launch, then a missing mode, then missing git.
    static func atLaunch(firstLaunch: Bool, needsModeChoice: Bool, gitMissing: Bool) -> SetupReason? {
        if firstLaunch { return .first }
        if needsModeChoice { return .mode }
        return gitMissing ? .git : nil
    }
}

/// Whether Heres runs from a place that stays: not translocated, and not on a read-only volume such as its disk image.
enum AppLocation: String, Sendable {
    case stable, translocated, readOnly

    static func check(bundleURL: URL) -> AppLocation {
        // macOS offers no supported test for translocation; its copies live under an AppTranslocation folder
        if bundleURL.path.contains("/AppTranslocation/") { return .translocated }
        if (try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]))?.volumeIsReadOnly == true { return .readOnly }
        return .stable
    }

    /// The failure's message for an action refused outside a stable place.
    static let refusal = "Heres is running from a place that won't stay. Quit Heres, drag it to Applications and open it from there."
}

/// Whether Add to Claude App can work: the Claude app is installed, and Heres runs from an Applications folder, where `Heres.mcpb`'s script looks.
enum ClaudeAppState: String, Sendable {
    case notInstalled, elsewhere, ready

    /// Claude's desktop app.
    static let bundleIdentifier = "com.anthropic.claudefordesktop"

    /// The state for the Claude app's location, nil when it isn't installed, and Heres' bundle, with links resolved.
    static func check(claudeApp: URL?, bundleURL: URL, home: URL) -> ClaudeAppState {
        guard claudeApp != nil else { return .notInstalled }
        let folders = [home.appendingPathComponent("Applications", isDirectory: true), URL(fileURLWithPath: "/Applications", isDirectory: true)]
        let places = folders.map { $0.resolvingSymlinksInPath().appendingPathComponent("Heres.app").path }
        return places.contains(resolved(bundleURL).path) ? .ready : .elsewhere
    }

    // follows links on the bundle itself even when their target is missing, which resolvingSymlinksInPath leaves unresolved
    private static func resolved(_ url: URL) -> URL {
        var url = url.standardizedFileURL
        for _ in 0..<16 {
            guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: url.path) else { break }
            url = URL(fileURLWithPath: target, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
        }
        return url.deletingLastPathComponent().resolvingSymlinksInPath().appendingPathComponent(url.lastPathComponent)
    }
}

/// Starts Apple's Command Line Tools installer, and remembers for this launch that it was asked for.
@MainActor final class GitToolsInstaller {
    private(set) var requested = false
    private let xcodeSelect: URL

    init(xcodeSelect: URL = URL(fileURLWithPath: "/usr/bin/xcode-select")) {
        self.xcodeSelect = xcodeSelect
    }

    /// Runs `xcode-select --install`, which opens Apple's dialog, and returns once it exits.
    func request() async throws(SetupError) {
        let run: ClaudeRun
        do throws(ProgramError) {
            run = try await Program.run(xcodeSelect, ["--install"], in: nil, environment: nil, timeout: .seconds(60))
        } catch {
            switch error {
            case .launch(let reason): throw SetupError(message: "Heres couldn't run \(xcodeSelect.path): \(reason)")
            case .timeout: throw SetupError(message: "\(xcodeSelect.path) took too long and was stopped.")
            }
        }
        try Self.outcome(exitCode: run.exitCode, output: run.stdout + run.stderr).get()
        requested = true
    }

    /// The outcome of `xcode-select --install`'s exit status and output: requested, or the failure to show.
    nonisolated static func outcome(exitCode: Int32, output: String) -> Result<Void, SetupError> {
        // any other run counts as requested, "already installed" included, and the git check then decides
        guard output.localizedCaseInsensitiveContains("no install could be requested") else { return .success(()) }
        return .failure(SetupError(message: output.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
}
