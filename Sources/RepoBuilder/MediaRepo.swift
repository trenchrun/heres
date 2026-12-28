import Foundation

/// The repo the `media` web fixtures are recorded from: a pet insurance team's launch material, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum MediaRepo {
    private static let you = "Priya Nair <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit, so the worktree overview's last activity is the same on every run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)

    /// Builds the history in a new temporary repo, on branch `main`, with an uncommitted edit and an untracked Photoshop file.
    public static func make() throws -> RepoBuilder {
        let repo = try RepoBuilder()
        do {
            try build(repo)
        } catch {
            try? repo.remove()
            throw error
        }
        return repo
    }

    private static func build(_ repo: RepoBuilder) throws {
        try repo.config("user.email", "you@example.com")
        try repo.write("launch/brief.rtf", bytes: brief(catAge: 12, launchDay: "4 March"))
        try repo.write("launch/terms.rtf", bytes: terms(claimDays: 10))
        try repo.write("art/badge.psd", bytes: badge(radius: 70))
        try repo.write("art/logo.sketch", bytes: logo(version: 1))
        try repo.write("sound/jingle.wav", bytes: Wav.silence(seconds: 6))
        try repo.write("print/tag.stl", bytes: Stl.solid(tag))
        try repo.commit("Add the launch material", author: you)

        try repo.write("launch/brief.rtf", bytes: brief(catAge: 15, launchDay: "4 March"))
        try repo.commit("Cover cats up to 15" + claudeTrailer, author: you)

        try repo.write("launch/terms.rtf", bytes: terms(claimDays: 5))
        try repo.commit("Pay claims within 5 days" + claudeTrailer, author: you)

        try repo.write("art/badge.psd", bytes: badge(radius: 120))
        try repo.write("art/logo.sketch", bytes: logo(version: 2))
        try repo.commit("Bigger badge", author: you)

        try repo.write("art/badge.psd", bytes: badge(radius: 120, caption: "Badge by Tom Reed"))
        try repo.commit("Credit the badge's artist" + claudeTrailer, author: you)

        try repo.write("sound/jingle.wav", bytes: Wav.silence(seconds: 4))
        try repo.commit("Shorter jingle", author: you)

        try repo.delete("print/tag.stl")
        try repo.commit("Drop the pet tag", author: you)

        try repo.write("launch/brief.rtf", bytes: brief(catAge: 15, launchDay: "11 March"))
        try repo.write("art/badge-dog.psd", bytes: Psd.circle(radius: 90, color: 0xE67828, background: 0xF3EDE4))
        for path in ["launch/brief.rtf", "art/badge-dog.psd"] { try repo.touch(path, at: changedAt) }
    }

    private static func brief(catAge: Int, launchDay: String) -> Data {
        Rtf.document(title: "Launch brief", [
            "Paws & Claws launches its new plans on \(launchDay).",
            "Who it is for: owners of older pets, whom most insurers turn away.",
            "Dogs are covered up to age 12.",
            "Cats are covered up to age \(catAge).",
            "Rabbits are covered up to age 8.",
            "The message: cover that stays when your pet needs it most.",
            "Where it shows: the website, the app, and posters at 120 partner vets.",
            "Priya signs off the artwork, the jingle and the terms a week before launch.",
        ])
    }

    // 60 clauses, the last on a page after the first
    private static func terms(claimDays: Int) -> Data {
        let covers = [
            "vet fees", "dental care", "medicine", "hospital stays", "scans", "surgery", "physio", "special food", "travel abroad", "lost pet adverts",
            "kennel fees", "liability claims",
        ]
        let rules: [(String) -> String] = [
            { "We cover \($0) up to your yearly limit." },
            { "Cover for \($0) starts after 14 days." },
            { "Keep your receipts for \($0)." },
            { "Claim for \($0) within 90 days." },
            { "One excess a year applies to \($0)." },
        ]
        let clauses = covers.flatMap { cover in rules.map { $0(cover) } }.dropLast() + ["We pay every claim within \(claimDays) days of approving it."]
        return Rtf.document(title: "Policy terms", clauses.enumerated().map { "\($0 + 1). \($1)" })
    }

    private static func badge(radius: Int, caption: String? = nil) -> Data {
        Psd.circle(radius: radius, color: 0x2A9D8F, background: 0xF6D8C2, caption: caption)
    }

    // bytes no app reads as a Sketch document, with a NUL so git reads them as binary
    private static func logo(version: UInt8) -> Data {
        Data("Paws & Claws logo".utf8) + Data([0, version])
    }

    // a six-sided tag, 30 wide, 20 high and 3 deep, standing up so macOS draws its face
    private static let tag: [Stl.Triangle] = {
        let outline: [(x: Float, z: Float)] = [(0, 10), (7, 0), (23, 0), (30, 10), (23, 20), (7, 20)]
        let front: [SIMD3<Float>] = outline.map { SIMD3<Float>($0.x, 0, $0.z) }
        let back: [SIMD3<Float>] = outline.map { SIMD3<Float>($0.x, 3, $0.z) }
        var triangles: [Stl.Triangle] = []
        for at in 1..<outline.count - 1 {
            triangles.append((front[0], front[at], front[at + 1]))
            triangles.append((back[0], back[at + 1], back[at]))
        }
        for at in outline.indices {
            let next = (at + 1) % outline.count
            triangles.append((front[at], back[at], back[next]))
            triangles.append((front[at], back[next], front[next]))
        }
        return triangles
    }()
}
