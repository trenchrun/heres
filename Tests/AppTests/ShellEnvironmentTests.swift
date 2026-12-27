import Foundation
import Testing
@testable import Heres

private let homebrewPath = "/opt/homebrew/bin:/usr/local/bin"

/// A scratch folder with a shell, a home folder, and the folder the environment's file is written in.
private final class Scratch {
    let root: URL
    var temporary: URL { root.appendingPathComponent("temporary", isDirectory: true) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-shell-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: root)
    }

    @discardableResult func write(_ path: String, _ text: String, permissions: Int = 0o755) throws -> URL {
        let file = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: file.path)
        return file
    }

    // the script runs its fourth argument, the command after -l -i -c, as a login shell does after the profile
    func environment(profile: String, inherited: [String: String] = ["PATH": "/usr/bin:/bin"], timeout: Duration = .seconds(10)) throws -> ShellEnvironment {
        let shell = try write("shell", "#!/bin/sh\n[ \"$1 $2 $3\" = '-l -i -c' ] || exit 9\n\(profile)\neval \"$4\"\n")
        return ShellEnvironment(shell: shell, home: root, inherited: inherited, timeout: timeout, temporaryFolder: temporary)
    }

    var leftFiles: [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: temporary.path)) ?? ["unreadable"]
    }
}

@Suite struct ShellEnvironmentTests {
    @Test func theProfilesVariablesAreReadWithNewlinesAndWithoutTheShellsOwn() async throws {
        let scratch = try Scratch()
        let shell = try scratch.environment(profile: "export PATH=/profile/bin:/usr/bin KEY='one\ntwo=2' EMPTY= SHLVL=3 OLDPWD=/")

        let environment = await shell.read()

        #expect(environment == ["PATH": "/profile/bin:/usr/bin", "KEY": "one\ntwo=2", "EMPTY": ""])
        #expect(scratch.leftFiles == [])
    }

    @Test func theShellStartsInTheHomeFolderWithNothingOnStdin() async throws {
        let scratch = try Scratch()
        let shell = try scratch.environment(profile: "HERE=$(pwd -P) INPUT=\"$(cat)\"; export HERE INPUT")

        let environment = await shell.read()

        #expect(environment["HERE"].map { URL(fileURLWithPath: $0).resolvingSymlinksInPath() } == scratch.root.resolvingSymlinksInPath())
        #expect(environment["INPUT"] == "")
    }

    @Test func aNoisyProfileThatKeepsFilesFromBeingOverwrittenIsRead() async throws {
        let scratch = try Scratch()
        let shell = try scratch.environment(profile: "echo NOISE=1; echo NOISE=2 >&2; export KEY=1; set -o noclobber")

        #expect(await shell.read() == ["PATH": "/usr/bin:/bin", "KEY": "1"])
    }

    @Test func aBackgroundProcessThatKeepsTheOutputOpenDoesntHoldTheRead() async throws {
        let scratch = try Scratch()
        let shell = try scratch.environment(profile: "sleep 60 & export KEY=$!")

        let environment = await shell.read()
        let background = try #require(environment["KEY"].flatMap(Int32.init))

        // it still ran when the read returned
        #expect(kill(background, SIGTERM) == 0)
    }

    @Test(arguments: ["exit 1", "exit 0", "unset PATH", "kill -9 $$"])
    func aShellThatFailsOrGivesNoPathFallsBackToTheInheritedEnvironment(profile: String) async throws {
        let scratch = try Scratch()
        let inherited = ["PATH": "/usr/bin:/usr/local/bin:/bin", "LANG": "en_US.UTF-8", "PWD": "/", "SHLVL": "1"]
        let shell = try scratch.environment(profile: "export KEY=1; \(profile)", inherited: inherited)

        #expect(await shell.read() == ["PATH": "\(homebrewPath):/usr/bin:/bin", "LANG": "en_US.UTF-8"])
        #expect(scratch.leftFiles == [])
    }

    @Test func aShellThatIsntThereFallsBackWithTheSystemsPath() async throws {
        let scratch = try Scratch()
        let shell = ShellEnvironment(
            shell: scratch.root.appendingPathComponent("none"), home: scratch.root, inherited: [:], timeout: .seconds(10), temporaryFolder: scratch.temporary
        )

        #expect(await shell.read() == ["PATH": "\(homebrewPath):/usr/bin:/bin:/usr/sbin:/sbin"])
        #expect(scratch.leftFiles == [])
    }

    @Test func aSlowShellIsStoppedWithItsGroupAndFallsBack() async throws {
        let scratch = try Scratch()
        let shell = try scratch.environment(profile: "trap '' TERM; sleep 60 & echo $! > child; wait", timeout: .seconds(2))

        let environment = await shell.read()
        let child = try #require(Int32(try String(contentsOf: scratch.root.appendingPathComponent("child"), encoding: .utf8).trimmingCharacters(in: .newlines)))

        #expect(environment == ["PATH": "\(homebrewPath):/usr/bin:/bin"])
        #expect(await eventually { kill(child, 0) != 0 })
        #expect(scratch.leftFiles == [])
    }

    @Test func aBareNameIsFoundInThePathsAbsoluteFoldersInOrder() throws {
        let scratch = try Scratch()
        let second = try scratch.write("second/tool", "")
        try scratch.write("third/tool", "")
        try scratch.write("first/tool", "", permissions: 0o644)
        try scratch.write("relative/tool", "")
        try FileManager.default.createDirectory(at: scratch.root.appendingPathComponent("folder/tool"), withIntermediateDirectories: true)
        let folders = ["first", "folder", "second", "third"].map { scratch.root.appendingPathComponent($0).path }

        let found = ShellEnvironment.find("tool", folder: scratch.root, path: (["relative", ""] + folders).joined(separator: ":"))

        #expect(found?.path == second.path)
        #expect(ShellEnvironment.find("missing", folder: scratch.root, path: folders.joined(separator: ":")) == nil)
    }

    @Test func aNameWithASlashIsAPathFromTheFolderOrAbsolute() throws {
        let scratch = try Scratch()
        let tool = try scratch.write("site/bin/tool", ""), site = scratch.root.appendingPathComponent("site", isDirectory: true)

        #expect(ShellEnvironment.find("bin/tool", folder: site, path: "")?.path == tool.path)
        #expect(ShellEnvironment.find("./bin/tool", folder: site, path: "")?.standardizedFileURL.path == tool.standardizedFileURL.path)
        #expect(ShellEnvironment.find(tool.path, folder: scratch.root, path: "")?.path == tool.path)
        #expect(ShellEnvironment.find("bin", folder: site, path: site.path) == nil)
        #expect(ShellEnvironment.find("./bin", folder: site, path: "") == nil)
    }
}
