import Foundation
import GitCore

/// Writes the bundled Claude Code skills into Heres' Application Support folder, where `~/.claude/skills` links to them.
@MainActor
final class AgentSkills {
    static let names = ["heres", "heres-links"]
    private static let linksSkill = "heres-links"
    private static let hidingKey = "disable-model-invocation"

    /// `skills` in the state file's folder.
    static func folder(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("skills", isDirectory: true)
    }

    /// The skill text with `disable-model-invocation: true` as its frontmatter's last line, or unchanged when `modelInvocation`.
    static func skillText(_ text: String, modelInvocation: Bool) throws(GitError) -> String {
        var lines = text.components(separatedBy: "\n")
        guard lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---") else {
            throw .invalidRequest(field: "frontmatter", reason: "is missing: the text must open with a --- line, and another must close it")
        }
        if lines[1..<end].contains(where: { $0.hasPrefix("\(hidingKey):") }) {
            throw .invalidRequest(field: "frontmatter", reason: "already sets \(hidingKey)")
        }
        guard !modelInvocation else { return text }
        lines.insert("\(hidingKey): true", at: end)
        return lines.joined(separator: "\n")
    }

    private let bundled: URL
    private let folder: URL
    /// The latest write's error message, nil after a success.
    private(set) var failure: String?

    init(bundled: URL, folder: URL) {
        self.bundled = bundled
        self.folder = folder
    }

    /// Replaces each skill's folder with the bundled one, hiding `heres-links` from Claude when `links` is off; records and logs a failure.
    func install(links: Bool) {
        do throws(SkillsFailure) {
            try write(links: links)
            failure = nil
        } catch {
            let message = "Heres couldn't write its Claude Code skills to \(folder.path): \(error.reason)"
            failure = message
            NSLog("%@", message)
        }
    }

    private func write(links: Bool) throws(SkillsFailure) {
        let manager = FileManager.default
        // every check runs before anything is replaced, so a broken bundle leaves the installed skills as they were
        for name in Self.names where !manager.fileExists(atPath: skillFile(name, in: bundled).path) {
            throw SkillsFailure(reason: "\(skillFile(name, in: bundled).path) is missing")
        }
        let linksFile = skillFile(Self.linksSkill, in: bundled)
        let text: String
        do {
            text = try String(contentsOf: linksFile, encoding: .utf8)
        } catch {
            throw SkillsFailure(reason: "\(linksFile.path) couldn't be read: \(error.localizedDescription)")
        }
        let linksText: String
        do throws(GitError) {
            linksText = try Self.skillText(text, modelInvocation: links)
        } catch {
            var message = "\(error)"
            if case .failure(_, let text) = BridgeReply(error) { message = text }
            throw SkillsFailure(reason: "\(linksFile.path): \(message)")
        }

        let staging = folder.appendingPathComponent(".installing", isDirectory: true)
        do {
            if manager.fileExists(atPath: staging.path) { try manager.removeItem(at: staging) }
            try manager.createDirectory(at: staging, withIntermediateDirectories: true)
            for name in Self.names {
                try manager.copyItem(at: skillFolder(name, in: bundled), to: skillFolder(name, in: staging))
            }
            try Data(linksText.utf8).write(to: skillFile(Self.linksSkill, in: staging), options: .atomic)
            for name in Self.names {
                _ = try manager.replaceItemAt(skillFolder(name, in: folder), withItemAt: skillFolder(name, in: staging))
            }
            try manager.removeItem(at: staging)
        } catch {
            try? manager.removeItem(at: staging)
            throw SkillsFailure(reason: error.localizedDescription)
        }
    }

    private func skillFolder(_ name: String, in folder: URL) -> URL {
        folder.appendingPathComponent(name, isDirectory: true)
    }

    private func skillFile(_ name: String, in folder: URL) -> URL {
        skillFolder(name, in: folder).appendingPathComponent("SKILL.md", isDirectory: false)
    }
}

private struct SkillsFailure: Error {
    let reason: String
}
