import Foundation
import GitCore

/// The repo the `website` web fixtures are recorded from: a small website's history by its owner, a teammate and agents, with drafts in worktrees and online.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum WebsiteRepo {
    private static let you = "Sam Rivera <you@example.com>"
    private static let ana = "Ana Lima <ana@example.com>"
    private static let codex = "Codex <noreply@openai.com>"
    private static let claude = "Claude <noreply@anthropic.com>"
    private static let sessionLine = "Claude-Session: https://claude.ai/code/session_01PawsClawsGallery7Kx2"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit's date, so a folder's changes are its last activity on each run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)
    // a version's message holds its folder's path, so the same path on every run keeps the versions' hashes
    private static let directory = URL(fileURLWithPath: "/tmp/heres-website-fixture", isDirectory: true)

    /// Builds the history in a fixed folder, on `main`, with worktrees beside it, uncommitted changes and Heres' versions; returns the versions oldest first.
    public static func make() async throws -> sending (repo: RepoBuilder, versions: [KeptVersion]) {
        // a previous run's folder, left when it failed before removing it
        if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        let repo = try RepoBuilder(in: directory)
        do {
            return (repo, try await build(repo))
        } catch {
            try? repo.remove()
            throw error
        }
    }

    private static func build(_ repo: RepoBuilder) async throws -> [KeptVersion] {
        var versions: [KeptVersion] = []
        try repo.config("user.email", "you@example.com")
        try repo.write("index.html", """
            <!doctype html>
            <title>Paws & Claws Pet Insurance</title>
            <link rel="stylesheet" href="styles.css">
            <h1>Pet insurance that keeps up with your pets</h1>
            <p>Cover for cats and dogs, from their first vet visit.</p>
            <a href="plans.html">See the plans</a>

            """)
        try repo.write("styles.css", """
            body { font-family: system-ui, sans-serif; margin: 0; color: #222; }
            h1 { font-size: 2.5rem; }
            footer { padding: 2rem; background: #f4f1ea; }

            """)
        try repo.write("footer.html", """
            <footer>
              <a href="index.html">Home</a>
              <a href="plan.html">Plans</a>
              <p>© Paws & Claws</p>
            </footer>

            """)
        try repo.commit("Start the pet insurance site", author: you)

        try repo.write("plans.html", """
            <!doctype html>
            <title>Plans · Paws & Claws</title>
            <link rel="stylesheet" href="styles.css">
            <h1>Our plans</h1>
            <p>Every plan includes 24/7 vet advise by phone.</p>
            <h2>Cats</h2>
            <p>Basic: $12 a month. Complete: $24 a month.</p>
            <h2>Dogs</h2>
            <p>Basic: $18 a month. Complete: $34 a month.</p>

            """)
        try repo.commit("Add the plans page\n\nLists the cat and dog plans with their monthly prices." + claudeTrailer, author: you)

        try replace("plan.html", with: "plans.html", in: "footer.html", of: repo)
        try repo.commit("Fix the footer links", author: ana)

        try newFooter(repo)

        try repo.branch("faq-page")
        try repo.checkout("faq-page")
        try repo.write("faq.html", """
            <!doctype html>
            <title>FAQ · Paws & Claws</title>
            <h1>Questions and answers</h1>
            <h2>When does cover start?</h2>
            <p>The day after you sign up.</p>

            """)
        try repo.commit("Add the FAQ page" + claudeTrailer, author: you)
        try repo.checkout("main")
        try repo.merge(["faq-page"], message: "Merge branch 'faq-page'", author: you)
        try repo.deleteBranch("faq-page")
        try repo.tag("launch")

        try repo.branch("contact-form")
        try repo.checkout("contact-form")
        try repo.write("contact.html", """
            <!doctype html>
            <title>Contact · Paws & Claws</title>
            <h1>Contact us</h1>
            <form action="/contact" method="post">
              <label>Email <input type="email" name="email" required></label>
              <label>Message <textarea name="message"></textarea></label>
              <button>Send</button>
            </form>

            """)
        try repo.commit("Add the contact page" + claudeTrailer, author: you)
        try repo.checkout("main")
        try repo.squashMerge("contact-form", message: "Add a contact form\n\nVisitors can write to us from the contact page." + claudeTrailer, author: you)
        try repo.deleteBranch("contact-form")

        try repo.branch("spring-sale")
        try repo.checkout("spring-sale")
        let banner = "<div class=\"sale\">Spring sale: 20% off your first three months of any plan, for cats and dogs alike</div>\n"
        try replace("<h1>", with: banner + "<h1>", in: "index.html", of: repo)
        try repo.commit("Add the spring sale banner", author: you)
        try repo.branch("sale-banner")
        try replace(banner, with: "<div class=\"sale\">Spring sale: 20% off for three months</div>\n", in: "index.html", of: repo)
        try repo.commit("Shorten the sale text", author: ana)
        try repo.checkout("main")

        try replace("Pet insurance that keeps up with your pets", with: "Care for every paw, at every age", in: "index.html", of: repo)
        try repo.commit("Change the hero text", author: you)

        let quietRiver = repo.builder(forWorktree: try repo.addWorktree(detachedAt: "HEAD", folder: "quiet-river"))
        try replace("color: #222; }", with: "color: #eee; background: #121212; }", in: "styles.css", of: quietRiver)
        try replace("background: #f4f1ea;", with: "background: #1e1e1e;", in: "styles.css", of: quietRiver)
        try quietRiver.commit("Try a darker theme", author: codex)

        let dogs = "<p>Basic covers accidents for $18 a month. Complete adds illness and checkups for $34 a month.</p>"
        try replace("<p>Basic: $18 a month. Complete: $34 a month.</p>", with: dogs, in: "plans.html", of: repo)
        // between the dates of the darker theme and of the next commit
        versions.append(try await keepVersion(of: repo, .turn, agent: "Claude", at: 990))
        try repo.commit("Reword the dog plans" + claudeTrailer, author: you)

        let pricingPage = try newPricingPage(repo)
        try onlineCopy(repo)

        try repo.branch("worktree-bright-running-fox")
        let brightRunningFox = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "worktree-bright-running-fox", folder: "bright-running-fox"))

        try repo.write("notes.txt", "Ask Ana about the breeds.\n")
        versions.append(try await keepVersion(of: repo, .settled, at: 2400))
        try brightRunningFox.write("gallery.html", "<!doctype html>\n<title>Gallery</title>\n<h1>Pets</h1>\n")
        versions.append(try await keepVersion(of: brightRunningFox, .turn, agent: "Claude", at: 2700))
        try replace("<h1>Our plans</h1>", with: "<h1>Plans for every pet</h1>", in: "plans.html", of: repo)
        versions.append(try await keepVersion(of: repo, .continuing, at: 3000))
        // more thumbnails than a version's record lists, deleted after the version
        try brightRunningFox.write("gallery.html", "<!doctype html>\n<title>Gallery · Paws & Claws</title>\n<h1>Our members' pets</h1>\n")
        for pet in 1...52 { try brightRunningFox.write(String(format: "gallery/pet-%02d.svg", pet), thumbnail(pet)) }
        // a sparse file over the size limit, which the version leaves out without git reading it
        try brightRunningFox.write("gallery/walk.mov", bytes: Data())
        let movie = try FileHandle(forWritingTo: brightRunningFox.root.appendingPathComponent("gallery/walk.mov"))
        try movie.truncate(atOffset: UInt64(KeptVersions.largeFileLimit + 1))
        try movie.close()
        versions.append(try await keepVersion(of: brightRunningFox, .turn, agent: "Claude", at: 3300))
        try brightRunningFox.delete("gallery")

        try replace("</table>\n", with: "</table>\n<p>Prices are per month.</p>\n", in: "pricing.html", of: pricingPage)
        try repo.write("notes.txt", "Ask Ana about the dog breed list.\n")
        // last, after the commands that write an index
        try brightRunningFox.touch("gallery.html", at: changedAt)
        try pricingPage.touch("pricing.html", at: changedAt)
        for path in ["plans.html", "notes.txt"] { try repo.touch(path, at: changedAt) }
        return versions
    }

    private static func keepVersion(of folder: RepoBuilder, _ trigger: VersionTrigger, agent: String? = nil, at seconds: Int) async throws -> KeptVersion {
        let environment = ProcessInfo.processInfo.environment.merging(["HOME": folder.directory.path, "XDG_CONFIG_HOME": folder.directory.path]) { $1 }
        let client = try await GitClient.open(folder.root, runner: GitRunner(git: try GitLocator.find(), environment: environment))
        let temporary = folder.directory.appendingPathComponent("temporary", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        let at = Date(timeIntervalSince1970: TimeInterval(1_700_000_000 + seconds))
        guard let version = try await client.recordVersion(VersionRequest(trigger: trigger, agent: agent, at: at, temporaryFolder: temporary)) else {
            throw RepoBuilderError(arguments: ["recordVersion"], exitCode: 1, output: "\(folder.root.path) has no changes to keep")
        }
        return version
    }

    private static func thumbnail(_ pet: Int) -> String {
        let hue = pet * 360 / 52
        return "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 4 3\"><rect width=\"4\" height=\"3\" fill=\"hsl(\(hue) 60% 70%)\"/></svg>\n"
    }

    private static func newFooter(_ repo: RepoBuilder) throws {
        try repo.branch("new-footer")
        try repo.checkout("new-footer")
        try repo.write("footer.html", """
            <footer class="site-footer">
              <nav>
                <a href="index.html">Home</a>
                <a href="plans.html">Plans</a>
              </nav>
              <p class="legal">© Paws & Claws Pet Insurance</p>
            </footer>

            """)
        try repo.commit("Redesign the footer\n\nGroups the links in a nav and moves the legal line below them." + claudeTrailer, author: you)
        let social = "  <ul class=\"social\">\n    <li><a href=\"https://example.com/pawsandclaws\">Follow us</a></li>\n  </ul>\n"
        try replace("  </nav>\n", with: "  </nav>\n" + social, in: "footer.html", of: repo)
        try repo.commit("Add social links to the footer" + claudeTrailer, author: you)
        let phones = "@media (max-width: 600px) {\n  footer { padding: 1rem; font-size: 0.875rem; }\n}\n"
        try repo.write("styles.css", try text(of: "styles.css", in: repo) + phones)
        try repo.commit("Make the footer smaller on phones", author: you)
        try repo.checkout("main")

        try replace("Basic: $12 a month. Complete: $24 a month.", with: "Basic: $14 a month. Complete: $27 a month.", in: "plans.html", of: repo)
        try repo.commit("Update the cat prices", author: you)
        try repo.merge(["new-footer"], message: "Merge pull request #3 from sam/new-footer", author: you)
        try repo.deleteBranch("new-footer")
    }

    private static func newPricingPage(_ repo: RepoBuilder) throws -> RepoBuilder {
        try repo.branch("worktree-new-pricing-page")
        let folder = repo.builder(forWorktree: try repo.addWorktree(checkingOut: "worktree-new-pricing-page", folder: "new-pricing-page"))
        try folder.write("pricing.html", """
            <!doctype html>
            <title>Pricing · Paws & Claws</title>
            <link rel="stylesheet" href="styles.css">
            <h1>Pricing</h1>
            <p>Pick the cover that fits your pet.</p>

            """)
        try folder.commit("Add the new pricing page" + claudeTrailer, author: you)
        try replace("<p>Pick the cover that fits your pet.</p>\n", with: """
            <table>
              <tr><th></th><th>Basic</th><th>Complete</th></tr>
              <tr><td>Cats</td><td>$14</td><td>$27</td></tr>
              <tr><td>Dogs</td><td>$18</td><td>$34</td></tr>
            </table>

            """, in: "pricing.html", of: folder)
        try folder.commit("Compare plans in a table" + claudeTrailer, author: you)
        return folder
    }

    private static func onlineCopy(_ repo: RepoBuilder) throws {
        try repo.branch("online")
        try repo.checkout("online")
        try replace("vet advise", with: "vet advice", in: "plans.html", of: repo)
        try repo.commit("Fix a typo on the plans page", author: ana)
        try repo.write("breeds.html", "<!doctype html>\n<title>Dog breeds · Paws & Claws</title>\n<ul>\n  <li>Beagle</li>\n  <li>Labrador</li>\n</ul>\n")
        try repo.commit("Add the dog breed list", author: ana)
        try onlineDraft("opening-hours", from: "online", of: repo) {
            let hours = "<p>We answer from 9 to 5, Monday to Friday.</p>\n"
            try replace("<form action", with: hours + "<form action", in: "contact.html", of: repo)
            try repo.commit("Add the opening hours", author: ana)
        }
        try repo.checkout("online")
        try repo.squashMerge("refs/remotes/origin/opening-hours", message: "Say when we answer messages (#4)", author: ana)
        try repo.updateRef("refs/remotes/origin/main", to: "HEAD")
        try onlineDraft("claude/gallery-page-b306uy", from: "online", of: repo) { try galleryPage(repo) }
        try onlineDraft("spring-menu", from: "main", of: repo) {
            let menu = "<nav><a href=\"plans.html\">Plans</a> <a href=\"faq.html\">Questions</a> <a href=\"contact.html\">Contact</a></nav>\n"
            try replace("<h1>", with: menu + "<h1>", in: "index.html", of: repo)
            try repo.commit("Add a spring menu to the home page", author: ana)
        }
        try repo.checkout("main")
        try repo.deleteBranch("online")
        try repo.symbolicRef("refs/remotes/origin/HEAD", to: "refs/remotes/origin/main")
        // config only, never fetched: main tracks origin/main, which is three of Ana's commits ahead of it on no local branch
        try repo.config("remote.origin.url", "/fixtures/website-origin.git")
        try repo.config("remote.origin.fetch", "+refs/heads/*:refs/remotes/origin/*")
        try repo.config("branch.main.remote", "origin")
        try repo.config("branch.main.merge", "refs/heads/main")
    }

    // commits on a branch that only the online copy keeps
    private static func onlineDraft(_ name: String, from start: String, of repo: RepoBuilder, commits: () throws -> Void) throws {
        try repo.branch("online-draft", at: start)
        try repo.checkout("online-draft")
        try commits()
        try repo.updateRef("refs/remotes/origin/" + name, to: "HEAD")
        try repo.checkout("main")
        try repo.deleteBranch("online-draft")
    }

    private static func galleryPage(_ repo: RepoBuilder) throws {
        try repo.write("gallery.html", """
            <!doctype html>
            <title>Gallery · Paws & Claws</title>
            <link rel="stylesheet" href="styles.css">
            <h1>Gallery</h1>
            <ul>
              <li>Biscuit</li>
              <li>Miso</li>
            </ul>

            """)
        try repo.commit("Add a gallery page\n\nVisitors can see some of the pets we cover.\n\n" + sessionLine, author: claude)
        try replace("<h1>Gallery</h1>", with: "<h1>Meet the pets we look after</h1>", in: "gallery.html", of: repo)
        try replace("<li>Biscuit</li>", with: "<li>Biscuit, a beagle who loves the beach</li>", in: "gallery.html", of: repo)
        try replace("<li>Miso</li>", with: "<li>Miso, a cat with opinions</li>", in: "gallery.html", of: repo)
        try repo.commit("""
            Make the gallery friendlier

            The page now greets visitors, and each pet has a line of its own.

            Heres-Reply: 1f3a-1 Made the heading friendlier
            Heres-Reply: 1f3a-2 Added a few words about each pet
            \(sessionLine)
            """, author: claude)
    }

    private static func text(of path: String, in repo: RepoBuilder) throws -> String {
        try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
    }

    private static func replace(_ old: String, with new: String, in path: String, of repo: RepoBuilder) throws {
        let current = try text(of: path, in: repo)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try repo.write(path, current.replacingOccurrences(of: old, with: new))
    }
}
