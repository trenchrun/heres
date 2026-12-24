import Foundation

/// The repo the `nextsite` web fixtures are recorded from: a pet insurance site built with Next.js, edited by its owner and by Claude.
/// Later tests find its commits by subject, so the subjects are part of its contract.
public enum NextSiteRepo {
    private static let you = "Jordan Lee <you@example.com>"
    private static let claudeTrailer = "\n\nCo-Authored-By: Claude Sonnet 5 <noreply@anthropic.com>"
    // after the last commit, so the worktree overview's last activity is the same on every run
    private static let changedAt = Date(timeIntervalSince1970: 1_700_000_000 + 60 * 60)

    private static let layout = "app/layout.tsx"
    private static let home = "app/page.tsx"
    private static let pricing = "app/pricing/page.tsx"
    private static let contact = "app/contact/page.tsx"

    /// Builds the history in a new temporary repo, on branch `main`, with an uncommitted edit of the home page and an untracked contact page.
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
        try repo.write("package.json", packageText)
        try repo.write(".claude/launch.json", launchText)
        try repo.write(".gitignore", "node_modules/\n.next/\n")
        try repo.write(layout, layoutText)
        try repo.write(home, homeText)
        try repo.write(pricing, pricingText)
        try repo.write("app/globals.css", stylesText)
        try repo.commit("Start the site", author: you)

        try repo.write("app/(info)/about/page.tsx", aboutText)
        try replace(
            #"          <Link href="/pricing">Pricing</Link>"#,
            with: #"          <Link href="/pricing">Pricing</Link>"# + "\n" + #"          <Link href="/about">About us</Link>"#, in: layout, of: repo
        )
        try repo.commit("Add an about page" + claudeTrailer, author: you)

        try replace("<h1>Plans</h1>", with: "<h1>One price per pet, no surprises</h1>", in: pricing, of: repo)
        try replace("<li>Cats: from $12</li>", with: "<li>Cats: $14 a month</li>", in: pricing, of: repo)
        try replace("<li>Dogs: from $18</li>", with: "<li>Dogs: $18 a month</li>", in: pricing, of: repo)
        try repo.write("app/claims/[id]/page.tsx", claimText)
        try repo.commit("Clearer prices" + claudeTrailer, author: you)

        try replace("<h1>Pet insurance made simple</h1>", with: "<h1>Care for every paw, at every age</h1>", in: home, of: repo)
        try repo.write(contact, contactText)
        for path in [home, contact] { try repo.touch(path, at: changedAt) }
    }

    private static func replace(_ old: String, with new: String, in path: String, of repo: RepoBuilder) throws {
        let current = try String(contentsOf: repo.root.appendingPathComponent(path), encoding: .utf8)
        guard current.contains(old) else {
            throw RepoBuilderError(arguments: ["edit", path], exitCode: 1, output: "\(path) doesn't contain \(old)")
        }
        try repo.write(path, current.replacingOccurrences(of: old, with: new))
    }

    private static let packageText = """
        {
          "name": "pawsure-site",
          "private": true,
          "scripts": {
            "dev": "next dev",
            "build": "next build",
            "start": "next start"
          },
          "dependencies": {
            "next": "16.0.0",
            "react": "19.2.0",
            "react-dom": "19.2.0"
          }
        }

        """

    private static let launchText = """
        {
          "version": "0.0.1",
          "configurations": [
            {
              "name": "web",
              "runtimeExecutable": "npm",
              "runtimeArgs": ["run", "dev"],
              "port": 3000
            }
          ]
        }

        """

    private static let layoutText = """
        import Link from "next/link";
        import type { ReactNode } from "react";
        import "./globals.css";

        export const metadata = { title: "Pawsure pet insurance" };

        export default function RootLayout({ children }: { children: ReactNode }) {
          return (
            <html lang="en">
              <body>
                <nav>
                  <Link href="/">Home</Link>
                  <Link href="/pricing">Pricing</Link>
                </nav>
                <main>{children}</main>
              </body>
            </html>
          );
        }

        """

    private static let homeText = """
        import Link from "next/link";

        export default function Home() {
          return (
            <section className="hero">
              <h1>Pet insurance made simple</h1>
              <p>Cover for cats and dogs, from their first vet visit.</p>
              <Link className="button" href="/pricing">See the plans</Link>
            </section>
          );
        }

        """

    private static let pricingText = """
        export default function Pricing() {
          return (
            <section>
              <h1>Plans</h1>
              <ul className="plans">
                <li>Cats: from $12</li>
                <li>Dogs: from $18</li>
              </ul>
            </section>
          );
        }

        """

    private static let aboutText = """
        export default function About() {
          return (
            <section>
              <h1>About us</h1>
              <p>We are twelve people and nine pets.</p>
            </section>
          );
        }

        """

    private static let claimText = """
        export default async function Claim({ params }: { params: Promise<{ id: string }> }) {
          const { id } = await params;
          return (
            <section>
              <h1>Claim {id}</h1>
              <p>We answer within two days.</p>
            </section>
          );
        }

        """

    private static let contactText = """
        export default function Contact() {
          return (
            <section>
              <h1>Contact us</h1>
              <p>Write to help@pawsure.example, day or night.</p>
            </section>
          );
        }

        """

    private static let stylesText = """
        body { font-family: system-ui, sans-serif; margin: 0; color: #222; }
        nav { display: flex; gap: 1rem; padding: 1rem 2rem; background: #f4f1ea; }
        main { padding: 2rem; }
        .hero h1 { font-size: 2.5rem; }
        .button { display: inline-block; padding: 0.75rem 1.5rem; border-radius: 999px; background: #2f6f4f; color: #fff; }

        """
}
