import Foundation
import GitCore
import Testing
@testable import Heres

private let linksText = "---\nname: heres-links\ndescription: Cite history as links.\n---\n\n# Heres links\n"
private let hiddenLinksText = "---\nname: heres-links\ndescription: Cite history as links.\ndisable-model-invocation: true\n---\n\n# Heres links\n"
private let coreText = "---\nname: heres\ndescription: Use Heres on request.\n---\n\n# Heres\n\nRead `opening.md`.\n"
private let openingText = "# Opening Heres\n"

private struct Folders {
    let root: URL
    var bundled: URL { root.appendingPathComponent("bundle/skills", isDirectory: true) }
    var installed: URL { root.appendingPathComponent("support/skills", isDirectory: true) }

    init() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-skills-\(UUID().uuidString)", isDirectory: true)
        try write(coreText, to: "heres/SKILL.md", in: bundled)
        try write(openingText, to: "heres/opening.md", in: bundled)
        try write(linksText, to: "heres-links/SKILL.md", in: bundled)
    }

    func write(_ text: String, to path: String, in folder: URL) throws {
        let url = folder.appendingPathComponent(path, isDirectory: false)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    func installedText(_ path: String) throws -> String {
        try String(contentsOf: installed.appendingPathComponent(path, isDirectory: false), encoding: .utf8)
    }

    func installedFiles() throws -> [String] {
        let enumerator = try #require(FileManager.default.enumerator(atPath: installed.path))
        return enumerator.compactMap { $0 as? String }.sorted()
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@Suite @MainActor struct AgentSkillsTests {
    @Test func theFolderIsSkillsBesideTheStateFile() {
        let folder = AgentSkills.folder(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(folder == URL(fileURLWithPath: "/tmp/heres/skills", isDirectory: true))
    }

    @Test func bothSkillsAreWrittenIntoAMissingFolder() throws {
        let folders = try Folders()
        defer { folders.remove() }

        AgentSkills(bundled: folders.bundled, folder: folders.installed).install(links: true)

        #expect(try folders.installedFiles() == ["heres", "heres-links", "heres-links/SKILL.md", "heres/SKILL.md", "heres/opening.md"])
    }

    @Test func linksOffHidesTheLinksSkillFromClaude() throws {
        let folders = try Folders()
        defer { folders.remove() }

        AgentSkills(bundled: folders.bundled, folder: folders.installed).install(links: false)

        #expect(try folders.installedText("heres-links/SKILL.md") == hiddenLinksText)
    }

    @Test func linksOnAgainRestoresTheBundledLinksSkill() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let skills = AgentSkills(bundled: folders.bundled, folder: folders.installed)

        skills.install(links: false)
        skills.install(links: true)

        #expect(try folders.installedText("heres-links/SKILL.md") == linksText)
    }

    @Test func theHeresSkillIsTheBundlesWhenLinksAreOff() throws {
        let folders = try Folders()
        defer { folders.remove() }

        AgentSkills(bundled: folders.bundled, folder: folders.installed).install(links: false)

        #expect(try folders.installedText("heres/SKILL.md") == coreText)
        #expect(try folders.installedText("heres/opening.md") == openingText)
    }

    @Test func aFileTheBundleNoLongerHasIsGone() throws {
        let folders = try Folders()
        defer { folders.remove() }
        try folders.write("# Old\n", to: "heres/stale.md", in: folders.installed)

        AgentSkills(bundled: folders.bundled, folder: folders.installed).install(links: true)

        #expect(!FileManager.default.fileExists(atPath: folders.installed.appendingPathComponent("heres/stale.md").path))
    }

    @Test func aSuccessLeavesNoFailure() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let skills = AgentSkills(bundled: folders.bundled, folder: folders.installed)

        skills.install(links: true)

        #expect(skills.failure == nil)
    }

    @Test(arguments: ["heres-links", "heres-links/SKILL.md"]) func aMissingBundledSkillFailsNamingIt(_ removed: String) throws {
        let folders = try Folders()
        defer { folders.remove() }
        let skills = AgentSkills(bundled: folders.bundled, folder: folders.installed)
        try FileManager.default.removeItem(at: folders.bundled.appendingPathComponent(removed))

        skills.install(links: true)

        #expect(skills.failure?.contains(folders.bundled.appendingPathComponent("heres-links/SKILL.md").path) == true)
    }

    @Test func aMissingBundledSkillLeavesTheInstalledSkillsAsTheyWere() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let skills = AgentSkills(bundled: folders.bundled, folder: folders.installed)
        skills.install(links: false)
        try folders.write("# Changed\n", to: "heres/SKILL.md", in: folders.bundled)
        try FileManager.default.removeItem(at: folders.bundled.appendingPathComponent("heres-links"))

        skills.install(links: true)

        #expect(try folders.installedText("heres/SKILL.md") == coreText)
        #expect(try folders.installedText("heres-links/SKILL.md") == hiddenLinksText)
    }

    @Test func theNextSuccessfulInstallClearsTheFailure() throws {
        let folders = try Folders()
        defer { folders.remove() }
        let skills = AgentSkills(bundled: folders.bundled, folder: folders.installed)
        try FileManager.default.removeItem(at: folders.bundled.appendingPathComponent("heres-links"))
        skills.install(links: true)
        let failed = skills.failure != nil
        try folders.write(linksText, to: "heres-links/SKILL.md", in: folders.bundled)

        skills.install(links: true)

        #expect(failed)
        #expect(skills.failure == nil)
    }

    @Test(arguments: ["# Heres links\n", "---\nname: heres-links\n", "name: heres-links\n---\n# Heres links\n"])
    func skillTextRejectsTextWithoutFrontmatter(_ text: String) {
        #expect(throws: GitError.self) { try AgentSkills.skillText(text, modelInvocation: false) }
    }

    @Test(arguments: [false, true]) func skillTextRejectsFrontmatterThatAlreadySetsTheKey(_ modelInvocation: Bool) {
        #expect(throws: GitError.self) { try AgentSkills.skillText(hiddenLinksText, modelInvocation: modelInvocation) }
    }
}
