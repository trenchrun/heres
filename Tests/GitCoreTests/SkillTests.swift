import Foundation
import Testing
import GitCore

private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let references = ["opening.md", "notes.md", "version-notes.md", "selection.md", "reviews.md", "rendered.md", "file-views.md", "mcp.md"]

/// A skill's folder in the repo: `heres` lives in the plugin, `heres-links` in `skills/`.
private func skillFolder(_ name: String) -> URL {
    root.appendingPathComponent(name == "heres" ? "plugin/skills" : "skills", isDirectory: true).appendingPathComponent(name, isDirectory: true)
}

private func skillFile(_ name: String, _ file: String = "SKILL.md") -> URL {
    skillFolder(name).appendingPathComponent(file, isDirectory: false)
}

private func text(_ url: URL) throws -> String {
    try String(contentsOf: url, encoding: .utf8)
}

private func frontmatter(_ name: String) throws -> [(key: String, value: String)] {
    let lines = try text(skillFile(name)).components(separatedBy: "\n")
    try #require(lines.first == "---")
    let end = try #require(lines.dropFirst().firstIndex(of: "---"))
    return try lines[1..<end].map { line in
        let parts = line.split(separator: ":", maxSplits: 1)
        try #require(parts.count == 2, "\(line) isn't a key and a value on one line")
        return (String(parts[0]), parts[1].trimmingCharacters(in: .whitespaces))
    }
}

private func description(_ name: String) throws -> String {
    try #require(frontmatter(name).first { $0.key == "description" }?.value)
}

private func coreFiles() throws -> Set<String> {
    let core = try text(skillFile("heres"))
    let matches = core.matches(of: /[A-Za-z0-9_-]+\.md/).map { String($0.output) }
    return Set(matches)
}

private func heresFiles() throws -> [String] {
    try FileManager.default.contentsOfDirectory(atPath: skillFolder("heres").path).filter { !$0.hasPrefix(".") && $0 != "SKILL.md" }
}

private func bytes(_ url: URL) throws -> Int {
    try Data(contentsOf: url).count
}

@Suite struct SkillTests {
    @Test(arguments: ["heres", "heres-links"]) func frontmatterHoldsTheFoldersNameAndADescription(_ name: String) throws {
        let fields = try frontmatter(name)

        #expect(fields.map(\.key) == ["name", "description"])
        #expect(fields.first?.value == name)
    }

    @Test(arguments: ["heres", "heres-links"]) func descriptionIsAPlainYAMLValue(_ name: String) throws {
        let value = try description(name)

        #expect(!value.isEmpty)
        #expect(!value.contains(": ") && !value.contains(" #"))
        #expect(!"\"'[]{}>|*&!%@`#".contains(value.first ?? " "))
    }

    @Test func linksDescriptionIsWithinItsCap() throws {
        #expect(try description("heres-links").utf16.count <= AgentCosts.linksDescription)
    }

    @Test func heresDescriptionIsWithinItsCap() throws {
        #expect(try description("heres").utf16.count <= AgentCosts.skillDescription)
    }

    @Test func linksSkillIsWithinItsCap() throws {
        #expect(try bytes(skillFile("heres-links")) <= AgentCosts.linksSkill)
    }

    @Test func heresCoreIsWithinItsCap() throws {
        #expect(try bytes(skillFile("heres")) <= AgentCosts.skillCore)
    }

    @Test func everyReferenceFileIsWithinItsCap() throws {
        let files = try heresFiles().filter { $0.hasSuffix(".md") }

        #expect(!files.isEmpty)
        for file in files {
            #expect(try bytes(skillFile("heres", file)) <= AgentCosts.skillReference, "\(file)")
        }
    }

    @Test func coreNamesEachReferenceFile() throws {
        #expect(try coreFiles().isSuperset(of: references))
    }

    @Test func everyFileTheCoreNamesExists() throws {
        for file in try coreFiles() {
            #expect(FileManager.default.fileExists(atPath: skillFile("heres", file).path), "\(file)")
        }
    }

    @Test func everyFileBesideTheCoreIsNamedInIt() throws {
        #expect(Set(try heresFiles()).isSubset(of: try coreFiles()))
    }
}
