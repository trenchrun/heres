import AppKit

/// The About panel's credits: the tagline and the repo and Sponsors links.
enum AboutPanel {
    private static let repoURL = URL(string: "https://github.com/trenchrun/heres")!
    private static let sponsorsURL = URL(string: "https://github.com/sponsors/trenchrun")!

    /// Returns the credits as centered small system text, with links the panel opens in the default browser.
    static func credits() -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        let text: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize),
            .foregroundColor: NSColor.labelColor,
            .paragraphStyle: paragraph,
        ]
        let credits = NSMutableAttributedString(string: "A history viewer for Git\n\n", attributes: text)
        credits.append(NSAttributedString(string: "github.com/trenchrun/heres", attributes: text.merging([.link: repoURL]) { $1 }))
        credits.append(NSAttributedString(string: "\n", attributes: text))
        credits.append(NSAttributedString(string: "Sponsor on GitHub", attributes: text.merging([.link: sponsorsURL]) { $1 }))
        return credits
    }
}
