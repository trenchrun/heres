# Step 3: Open-source readiness

## Goal

The repo is ready to publish: an MIT license, an About panel with the repo and Sponsors links, GitHub's Sponsor button, and a README rewritten for strangers, with the wordmark header and screenshots.

**Before starting:**
- The user starts the GitHub Sponsors application early, because approval can take days. If the profile isn't live when `public-release` publishes, the links start working once it's approved.
- Identity decides the copyright holder, and is final once committed: the LICENSE stays in the published history.
  - Credited (the default): "Max Toskhoparan".
  - Pseudonymous: `trenchrun`.

## Files affected

- `LICENSE` (new): the MIT license, "Copyright (c) 2026 <holder>".
- `.github/FUNDING.yml` (new): `github: [trenchrun]`.
- `resources/Info.plist`: `NSHumanReadableCopyright` = "© 2026 <holder>. MIT License."
- `Sources/Heres/MainMenu.swift`: "About Heres" opens the standard About panel with credits.
- `Sources/Heres/AboutPanel.swift` (new): builds those credits.
- `branding/screenshots/light.png`, `branding/screenshots/dark.png` (new).
- `README.md`: rewritten.
- `CLAUDE.md`, as approved with the plan: the project paragraph says free and open source (MIT) rather than a personal tool.

## Change surface

**About panel.** "About Heres" calls `orderFrontStandardAboutPanel(options:)`. The name, icon, version and copyright come from the bundle. The credits are an attributed string:
- the line "A history viewer for Git";
- a link to `https://github.com/trenchrun/heres`;
- a link "Sponsor on GitHub" to `https://github.com/sponsors/trenchrun`.

The two URLs are constants in `AboutPanel.swift`. The links open in the default browser.

```swift
/// The About panel's credits: the tagline and the repo and Sponsors links.
enum AboutPanel {
    static func credits() -> NSAttributedString
}

NSApp.orderFrontStandardAboutPanel(options: [.credits: AboutPanel.credits()])
```

**README.** The sections, in order:
1. **Header:** a `<picture>` element showing `branding/wordmark-dark.svg` under `(prefers-color-scheme: dark)` and `branding/wordmark-light.svg` otherwise, with alt text "Heres". Under it, the tagline "A history viewer for Git on macOS." and the line "From Latin *hērēs*, heir: every commit inherits from the ones before it."
2. **Screenshot:** a `<picture>` element pairing `light.png` and `dark.png` the same way.
3. **What it does,** in four or five bullets:
   - the commit graph with branch lanes and merges;
   - the changed files;
   - side-by-side and word-level diffs;
   - live refresh;
   - writes only on a click or a menu command: Fetch (remote-tracking refs, tags and objects) and a fast-forward-only Pull of the checked-out branch;
   - the CLI and agent skill: open a commit from the terminal, and let an agent read what you've selected.
4. **Build from source:**
   - Requirements: macOS 14 or later, and Command Line Tools 16 or later or Xcode 16 or later.
   - The commands `scripts/build.sh release` and `scripts/install.sh`.

   `public-release` adds the Homebrew Install section above this one.
5. **Usage:** `heres [path]`, `--commit`, `--file` and `heres selection`, and linking the Claude Code skill.
6. **Development:** the current content (tests, mock mode, fixtures).
7. **Support:** the GitHub Sponsors link.
8. **License:**
   - MIT.
   - The sentence "Git is a trademark of Software Freedom Conservancy; Heres is not affiliated with the Git project."
   - "Inspired by the Log tab in JetBrains IDEs."

**Screenshots:**
- Captured from the real app, a window of about 1440×900 points, with a commit selected that has a readable diff.
- The repo shown has no personal data in its history beyond the chosen identity. With a pseudonymous identity, use a scratch repo built for the purpose.
- Capture the window alone, without its shadow: `screencapture -o -l <windowID>`. Get the window ID from `CGWindowListCopyWindowInfo` in a scratchpad script.
- For the dark version, launch with the `-AppleInterfaceStyle Dark` argument. If the web view ignores it, the user switches the system appearance by hand.
- Resize to 1600 px wide with `sips -Z 1600`, keeping each file under about 1 MB.

## Verification

- `swift test` and `scripts/build.sh release` still pass. The About panel is app shell, which has no automated tests under the `tdd` policy.
- Launch, asked first:
  - The About panel shows the icon, name, version, copyright, tagline and both links.
  - Each link opens the right page.
  - The screenshots are captured during this launch.
- The user reviews the screenshots.
- Every image path in the README exists. The rendered README is checked on the public repo page in `public-release`.
