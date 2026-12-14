import Foundation

/// Where Apple's `/usr/bin/git` stub looks for a real git: `DEVELOPER_DIR`, the `xcode-select` link, then the default folders.
public struct DeveloperTools: Sendable, Equatable {
    public var environment: [String: String]
    public var selectLink: URL
    public var defaultFolders: [URL]

    public init(environment: [String: String], selectLink: URL, defaultFolders: [URL]) {
        self.environment = environment
        self.selectLink = selectLink
        self.defaultFolders = defaultFolders
    }

    /// The process environment, `/var/db/xcode_select_link`, then Xcode's and the Command Line Tools' developer folders.
    public static var system: DeveloperTools {
        DeveloperTools(
            environment: ProcessInfo.processInfo.environment,
            selectLink: URL(fileURLWithPath: "/var/db/xcode_select_link"),
            defaultFolders: [
                URL(fileURLWithPath: "/Applications/Xcode.app/Contents/Developer"),
                URL(fileURLWithPath: "/Library/Developer/CommandLineTools"),
            ])
    }

    /// Whether the folder the stub uses holds an executable `usr/bin/git`.
    public func holdGit(fileManager: FileManager = .default) -> Bool {
        if let developerDir = environment["DEVELOPER_DIR"], !developerDir.isEmpty {
            let folder = URL(fileURLWithPath: developerDir)
            return Self.holdsGit(folder.pathExtension == "app" ? folder.appendingPathComponent("Contents/Developer") : folder, fileManager)
        }
        // the link itself, not its target, decides: a link to a removed folder still wins over the defaults
        if (try? fileManager.attributesOfItem(atPath: selectLink.path)) != nil {
            return Self.holdsGit(selectLink, fileManager)
        }
        return defaultFolders.contains { Self.holdsGit($0, fileManager) }
    }

    private static func holdsGit(_ folder: URL, _ fileManager: FileManager) -> Bool {
        GitLocator.isExecutableFile(folder.appendingPathComponent("usr/bin/git"), fileManager)
    }
}

/// Finds the git executable among known install locations.
public enum GitLocator {
    /// Apple's stub, which opens the Command Line Tools installer when no developer folder holds git.
    public static let appleStub = URL(fileURLWithPath: "/usr/bin/git")

    /// Homebrew on Apple silicon, Homebrew on Intel, then Apple's git, in that order of preference.
    public static let defaultCandidates: [URL] = [
        URL(fileURLWithPath: "/opt/homebrew/bin/git"),
        URL(fileURLWithPath: "/usr/local/bin/git"),
        appleStub,
    ]

    /// Returns the first candidate that is an executable file, following symlinks, taking Apple's stub only when the developer tools hold git.
    public static func find(
        candidates: [URL] = defaultCandidates, appleStub stub: URL = appleStub, developerTools: DeveloperTools = .system,
        fileManager: FileManager = .default
    ) throws(GitError) -> URL {
        var refusedStub = false
        for candidate in candidates where isExecutableFile(candidate, fileManager) {
            if candidate == stub, !developerTools.holdGit(fileManager: fileManager) {
                refusedStub = true
                continue
            }
            return candidate
        }
        if refusedStub { throw .developerToolsMissing }
        throw .gitNotFound(searched: candidates.map(\.path))
    }

    static func isExecutableFile(_ url: URL, _ fileManager: FileManager) -> Bool {
        var isDirectory: ObjCBool = false
        return fileManager.fileExists(atPath: url.path, isDirectory: &isDirectory) && !isDirectory.boolValue
            && fileManager.isExecutableFile(atPath: url.path)
    }
}
