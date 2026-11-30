# Step 1 — Scaffold: package, app shell, build and install scripts

## Goal

A buildable SwiftPM package whose app opens one window with a WKWebView showing `web/index.html` served through the `gitview://` scheme, loading an ES module. GitCore starts with the git locator. This proves the scheme handler and module loading that every later step builds on.

## Files affected

- `Package.swift` — package with the `GitCore` library, the `gitview` executable and the `GitCoreTests` test target.
- `Sources/GitCore/GitLocator.swift` — finds the git executable.
- `Sources/gitview/main.swift` — starts `NSApplication` with the app delegate.
- `Sources/gitview/AppDelegate.swift` — creates one window with the web view; a minimal app menu with Quit.
- `Sources/gitview/WebView.swift` — builds the configured `WKWebView` (scheme handler registered, loads `gitview://app/index.html`).
- `Sources/gitview/SchemeHandler.swift` — serves files from the bundle's `Resources/web/`.
- `web/index.html`, `web/js/main.js`, `web/js/version.js` — placeholder page: `main.js` imports `version.js` and shows its text, proving module loading.
- `resources/Info.plist` — the bundle's property list.
- `scripts/build.sh` — builds and assembles `build/gitview.app`.
- `scripts/install.sh` — copies the app to `~/Applications`.
- `Tests/GitCoreTests/GitLocatorTests.swift` — locator tests.

## Change surface

**Package.** swift-tools-version 6.0, Swift 6 language mode, platform macOS 14. Tests use Swift Testing, not XCTest. No package dependencies.

**GitLocator**
```swift
public enum GitLocator {
    public static let defaultCandidates: [URL]   // /opt/homebrew/bin/git, /usr/local/bin/git, /usr/bin/git
    public static func find(candidates: [URL] = defaultCandidates, fileManager: FileManager = .default) throws(GitError) -> URL
}
public enum GitError: Error, Equatable, Sendable { case gitNotFound(searched: [String]) }

let git = try GitLocator.find()
```
Returns the first candidate that is an executable file. `GitError` grows in step 2.

**Scheme handler.**
- Serves `gitview://app/<path>` from `Contents/Resources/web/<path>`, with the MIME type for `.html`, `.js`, `.css`, `.json`, `.svg`, `.png`, and `application/octet-stream` otherwise.
- Answers 404 for a missing file, and for any path that resolves outside `web/` (`..` segments, symlinks), without reading it.
- No caching headers needed; a request reads the file from disk.

**Web view.** Developer extras (Web Inspector) on in debug builds only. The page follows the system appearance (no forced appearance).

**Info.plist.** `CFBundleIdentifier` `local.gitview`, `CFBundleExecutable` `gitview`, `CFBundlePackageType` `APPL`, `LSMinimumSystemVersion` `14.0`, `NSPrincipalClass` `NSApplication`, `NSHighResolutionCapable`, version `0.1.0`. Document types come in step 8.

**build.sh** `[debug|release]` (default `debug`):
1. `swift build` for the `gitview` product in that configuration.
2. Recreate `build/gitview.app` with `Contents/MacOS/gitview`, `Contents/Info.plist` and `Contents/Resources/web/` (a copy of `web/` without `web/test/` and `web/dev-fixtures/`).
3. Sign ad hoc (`codesign --force --sign -`), then print the app's path.
Fails on the first error (`set -euo pipefail`), with the failing command's output.

**install.sh.** Builds release, replaces `~/Applications/gitview.app` (creating `~/Applications` if needed), prints where it went. The launcher link is added in step 8.

## Verification

- `swift test`: `GitLocatorTests`:
  - returns the first candidate that exists and is executable;
  - skips a candidate that exists but isn't executable, and a directory;
  - throws `gitNotFound` listing the searched paths when none qualifies.
  Candidates are files the test creates in a temporary directory.
- `scripts/build.sh debug` succeeds with no warnings, and `codesign --verify build/gitview.app` passes.
- Ask the user, then launch `open build/gitview.app` once: the window shows the text imported from `version.js`. If WebKit refuses the module, stop and ask before using the summary's fallback (concatenating the modules).
