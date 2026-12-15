import Foundation
import GitCore

/// The folder the `folder` web fixtures are recorded from: a writer's chapters and an image without git, kept in a history in Heres' own folder.
/// Later tests find its versions by their order, so the versions are part of its contract.
public enum FolderRepo {
    // a version's message holds its folder's path, so the same path on every run keeps the versions' hashes
    private static let directory = URL(fileURLWithPath: "/tmp/heres-folder-fixture", isDirectory: true)

    /// Builds the folder and its history at fixed dates, then leaves unsaved changes; returns the folder, a client on its history and the versions.
    public static func make() async throws -> (folder: URL, client: GitClient, versions: [CommitHash]) {
        // a previous run's folder, left when it failed before removing it
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        do {
            return try await build()
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    /// Deletes the folder and its history.
    public static func remove() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private static func build() async throws -> (folder: URL, client: GitClient, versions: [CommitHash]) {
        let folder = directory.appendingPathComponent("The Lighthouse", isDirectory: true)
        let histories = directory.appendingPathComponent("Versions", isDirectory: true)
        let environment = ProcessInfo.processInfo.environment.merging(["HOME": directory.path, "XDG_CONFIG_HOME": directory.path]) { $1 }
        let runner = GitRunner(git: try GitLocator.find(), environment: environment)

        try write("chapters/01-the-keeper.md", chapterOne, in: folder)
        try write("notes.txt", "Mara keeps the light on Skerry Rock.\nThe supply boat comes on Thursdays.\n", in: folder)
        try write("images/lighthouse.png", bytes: try image(night), in: folder)
        try write(".DS_Store", bytes: Data([0, 0, 0, 1, 66, 117, 100, 49]), in: folder)
        let client = try await FolderHistory.create(for: folder, in: histories, runner: runner, at: date(0))
        guard let first = try await client.resolveCommit(Revision("HEAD")) else {
            throw RepoBuilderError(arguments: ["FolderHistory.create"], exitCode: 1, output: "the history of \(folder.path) has no first version")
        }
        var versions = [first]

        let kept = "She had kept the light for eleven winters"
        try replace(kept + ".", with: kept + ", and never once let it go out.", in: "chapters/01-the-keeper.md", of: folder)
        try replace("Thursdays.\n", with: "Thursdays.\nHer brother Tam left for the mainland.\n", in: "notes.txt", of: folder)
        versions.append(try await keepVersion(of: client, .settled, at: 60 * 60, histories: histories))

        try write("chapters/02-the-storm.md", chapterTwo, in: folder)
        try replace("# The Keeper", with: "# Chapter One: The Keeper", in: "chapters/01-the-keeper.md", of: folder)
        versions.append(try await keepVersion(of: client, .turn, agent: "Claude", at: 2 * 60 * 60, histories: histories))

        try write("images/lighthouse.png", bytes: try image(dawn), in: folder)
        try replace("The storm came in from the west", with: "The storm came in from the north-west", in: "chapters/02-the-storm.md", of: folder)
        try replace("By morning the boat was gone.", with: "By morning the boat was gone, and so was the jetty.", in: "chapters/02-the-storm.md", of: folder)
        versions.append(try await keepVersion(of: client, .settled, at: 3 * 60 * 60, histories: histories))

        try replace("Tam's letter was still on the table.", with: "Tam's letter was still on the table, unopened.", in: "chapters/02-the-storm.md", of: folder)
        try write("chapters/03-the-light.md", "# The Light\n\nWhen the lamp failed, Mara climbed the tower with a candle.\n", in: folder)
        return (folder, client, versions)
    }

    private static func keepVersion(
        of client: GitClient, _ trigger: VersionTrigger, agent: String? = nil, at seconds: Int, histories: URL
    ) async throws -> CommitHash {
        guard let version = try await client.recordVersion(VersionRequest(trigger: trigger, agent: agent, at: date(seconds), temporaryFolder: histories)) else {
            throw RepoBuilderError(arguments: ["recordVersion"], exitCode: 1, output: "\(client.repo.root) has no changes to keep")
        }
        return version.hash
    }

    private static func date(_ seconds: Int) -> Date {
        Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + seconds))
    }

    private static func write(_ path: String, _ text: String, in folder: URL) throws {
        try write(path, bytes: Data(text.utf8), in: folder)
    }

    private static func write(_ path: String, bytes: Data, in folder: URL) throws {
        let url = folder.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: url)
    }

    private static func replace(_ old: String, with new: String, in path: String, of folder: URL) throws {
        let current = try String(contentsOf: folder.appendingPathComponent(path), encoding: .utf8)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try write(path, current.replacingOccurrences(of: old, with: new), in: folder)
    }

    private static func image(_ base64: String) throws -> Data {
        guard let data = Data(base64Encoded: base64) else {
            throw RepoBuilderError(arguments: ["write image"], exitCode: 1, output: "an image constant isn't valid base64")
        }
        return data
    }

    private static let chapterOne = """
        # The Keeper

        The lighthouse on Skerry Rock had one window that faced the town, and Mara kept it clean.

        She had kept the light for eleven winters. The town sent oil, bread and the occasional letter,
        and in return the light turned every night from dusk until the gulls woke.

        Her brother had said she would tire of it. She had not tired of it yet.

        """

    private static let chapterTwo = """
        # The Storm

        The storm came in from the west on the third night of March.

        Mara wound the clockwork twice before midnight, and twice more before dawn.
        Tam's letter was still on the table.

        By morning the boat was gone.

        """

    // 48×64, the tower at night
    private static let night = """
        iVBORw0KGgoAAAANSUhEUgAAADAAAABACAIAAADTQmMRAAAAaklEQVR42u3VsQ2AIBCGUSaxpnYIa2uGYE6HcAhrKhYwwcTmCO/yDfCq/9K2l1AlICAgICAg\
        oECgdp+vAQGNu3IeBgQE9Af0fDggICA7BATklwEB+WV2CAjIDgEB+WUzgI5SQwUEBLQcqAP2nPVHuwKJSwAAAABJRU5ErkJggg==
        """
    // 48×64, the tower at dawn
    private static let dawn = """
        iVBORw0KGgoAAAANSUhEUgAAADAAAABACAIAAADTQmMRAAAAZklEQVR42u3VQQ3AIBAEQOSckopARN9oqpLKqQOqgNCEzzXMZQXM53bLc7VUKUBAQEBAQECJ\
        QH1wQEDz3BHTAAEBLb39lwMCAtJDQEC2DAjIlukhICA9BARky34AOuqZKkBAQNuBXmJ9Jqqys0v6AAAAAElFTkSuQmCC
        """
}
