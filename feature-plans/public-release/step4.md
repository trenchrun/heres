# Step 4: Release pipeline and Homebrew tap

## Goal

`brew install trenchrun/tap/heres` installs Heres with no build tools and no Gatekeeper prompt. A version tag builds, tests and publishes the release archive, with notes grouped from the merged pull requests' labels. `--HEAD` builds from source as the fallback. The first release ships.

**Run attended, in `~/Projects/heres`.** The repo changes go through a pull request. Pushing the tag, creating the tap repo and archiving the private repo are outward actions the user confirms.

## Files affected

In `trenchrun/heres`, through one pull request:
- `scripts/package.sh` (new): builds the release app, checks it and packages the release archive with its checksum.
- `scripts/build.sh`: an optional `--disable-sandbox` argument, passed through to `swift build`.
- `.github/workflows/release.yml` (new): the tag-triggered release.
- `.github/release.yml` (new): the release notes' categories.
- `.gitignore`: `dist/`.
- `README.md`: Install puts Homebrew first.
- `docs/install.md`: the Homebrew section, updates and uninstalling.
- `CONTRIBUTING.md`: a line on how releases are made.
- `CLAUDE.md`, as approved with the plan:
  - `scripts/package.sh` and the release command in Commands.
  - The project paragraph says Heres is distributed through the Homebrew tap, ad-hoc signed and not notarized.

In the new public repo `trenchrun/homebrew-tap`:
- `Formula/heres.rb` (new): the formula.
- `README.md` (new): the one-line install.

## Change surface

**`scripts/build.sh [debug|release] [--disable-sandbox]`.** `--disable-sandbox` goes to every `swift build` call. Homebrew's source builds need it, because SwiftPM's sandbox can't run inside Homebrew's. Without it, nothing changes.

**`scripts/package.sh`** takes no arguments. It reads the version from `CFBundleShortVersionString` in `resources/Info.plist`.
- It runs `scripts/build.sh release`. Then it fails with a message unless each of these holds:
  - `codesign --verify --deep --strict` passes on the app;
  - `Contents/Helpers/heres` exists and is signed;
  - `Contents/Resources/plugin` exists;
  - `lipo -archs` on both executables prints `arm64`;
  - their minimum macOS (`LC_BUILD_VERSION` minos) is 14.0.
- It writes `dist/heres-<version>-arm64.tar.gz`. The archive holds one top-level folder, `heres-<version>/`, containing `Heres.app`, `LICENSE` and `README.md`. The skills and the plugin ship inside the app. It has no AppleDouble or extended-attribute entries (`tar --no-mac-metadata`).
- It writes `dist/heres-<version>-arm64.tar.gz.sha256` in `shasum -a 256` format.
- It prints the archive path, its sha256, and the download URL the formula will use: `https://github.com/trenchrun/heres/releases/download/v<version>/heres-<version>-arm64.tar.gz`.

**`.github/release.yml`:** the generated notes' categories, by label:
- Features: `enhancement`;
- Fixes: `bug`;
- Agent integration: `agent-integration`;
- Documentation: `documentation`;
- Other changes: `*`.

Dependabot's pull requests are excluded.

**`release.yml`:**
- Trigger: pushing a tag matching `v*`. Permissions: `contents: write`.
- Runs on `macos-15`, with `sudo xcode-select -s /Applications/Xcode_16.4.app`. Actions are pinned to SHAs as in `ci.yml`.
- Steps, in order. Any failure stops the run, so no release is created:
  1. checkout;
  2. setup-node with Node 24.
  3. The tag must equal `v` followed by `CFBundleShortVersionString`.
  4. `swift test`.
  5. `node --test 'web/test/**/*.test.js'`.
  6. `scripts/package.sh`.
  7. `gh release create <tag> dist/* --generate-notes`, titled "Heres <version>", authenticated with `GH_TOKEN` set to the workflow token. A notes header gives the archive's URL and sha256, ready to paste into the formula.

**Releasing,** recorded in `CONTRIBUTING.md` and `CLAUDE.md`:
1. A pull request bumps `CFBundleShortVersionString`. Versions follow semver; `0.x` while the CLI, MCP tools and settings may still change incompatibly.
2. After it merges, the maintainer tags `v<version>` on `main` and pushes the tag.
3. The maintainer updates the formula from the release notes.

**`Formula/heres.rb`:**
- **Metadata:**
  - `desc "Lightweight Git client"`
  - `homepage "https://github.com/trenchrun/heres"`
  - `url`: the release archive.
  - `sha256`
  - `license "MIT"`
  - `head "https://github.com/trenchrun/heres.git", branch: "main"`
- **Requirements:** `depends_on arch: :arm64` and `depends_on macos: :sonoma`.
- **Install:**
  - Stable installs from the archive.
  - `--HEAD` first checks for a Swift 6 toolchain: Command Line Tools 16 or later, or Xcode 16 or later. Otherwise it stops with a message pointing to `softwareupdate --list`. Then it runs `scripts/build.sh release --disable-sandbox`.
  - Both install the same layout:
    - `Heres.app` in `prefix`;
    - `bin/heres` as a symlink to `prefix/"Heres.app/Contents/Helpers/heres"`. The CLI finds its app by resolving that link.
- **Caveats** cover:
  - Running `heres [path]` in a repo.
  - Where the app is (`opt_prefix/Heres.app`).
  - How to make it show in Spotlight and Launchpad. Check in this step which works: the app where Homebrew puts it, or a link in `~/Applications`.
  - Adding the Claude Code plugin: `claude plugin install heres --marketplace trenchrun/heres`. It updates with `brew upgrade`.
  - That the app isn't notarized and opens normally when installed this way.
- **Test:**
  - Bad usage of `bin/heres` exits 2 and prints the usage text, without launching the app.
  - `bin/heres plugin path` prints a folder holding `.claude-plugin/plugin.json`.
  - `codesign --verify --deep --strict` passes on the installed app.

**README Install section:**
- `brew install trenchrun/tap/heres`, with the requirements line, linking `docs/install.md`.
- Building from source moves below it as the alternative.

**`docs/install.md`,** a Homebrew section above Build from source:
- `brew install trenchrun/tap/heres`. Requirements: Apple Silicon, macOS 14 or later.
- Don't download the release archive in a browser. macOS quarantines browser downloads and blocks the app.
- If `heres` is on PATH twice (`scripts/install.sh`'s link and Homebrew's), the first in PATH wins. `which -a heres` shows which.
- Updates: `brew upgrade heres`. The plugin follows in the next Claude Code session.
- Source fallback: `brew install --HEAD trenchrun/tap/heres`, which needs Command Line Tools 16 or later.
- **Uninstall:**
  - the plugin's uninstall from `docs/claude-code.md`, first;
  - `brew uninstall heres`;
  - optionally, remove `~/Library/Application Support/io.github.trenchrun.heres`, which holds the settings, the skills and the session records, and run `defaults delete io.github.trenchrun.heres`.

## Verification

1. `scripts/package.sh` locally. Then:
   - `tar -tzf` lists only the expected entries, with no `._` files.
   - In a copy extracted to the scratchpad, `codesign --verify --deep --strict` passes on the app, and `xattr -l` shows no `com.apple.quarantine`.
2. The step's pull request passes `CI` and squash-merges.
3. The user confirms the version, then the tag push. The release run goes green. The release has the archive, its `.sha256` and categorized notes.
4. The user confirms creating `trenchrun/homebrew-tap` and pushing the formula with the release's URL and sha256.
5. On this Mac:
   - `brew install trenchrun/tap/heres` succeeds.
   - `xattr -l "$(brew --prefix)/opt/heres/Heres.app"` shows no quarantine flag.
   - `codesign --verify --deep --strict` passes on the installed app.
   - `brew test heres` passes.
   - `brew audit --strict --online trenchrun/tap/heres` is clean.
   - `which -a heres` lists Homebrew's link.

   Don't use `spctl --assess`: it rejects every ad-hoc app, even though Gatekeeper only enforces that for quarantined ones.
6. Launch, asked first: `heres .` opens the repo. Check the Spotlight and Launchpad caveat. `claude plugin install heres --marketplace trenchrun/heres` installs the plugin from Homebrew's app.
7. `brew uninstall heres`, then `brew install --HEAD trenchrun/tap/heres` builds from source and passes the same checks.
8. The user confirms archiving the private `gitview` repo on GitHub (`gh repo archive`), unless they chose to keep it writable.
