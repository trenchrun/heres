# Step 5: Release pipeline and Homebrew tap

## Goal

`brew install <handle>/tap/kleio` installs Kleio with no build tools and no Gatekeeper prompt. A version tag builds, tests and publishes the release archive, and `--HEAD` builds from source as the fallback. The first release ships.

**Run attended:** pushing the tag and creating the tap repo are outward actions the user confirms.

## Files affected

In this repo:
- `scripts/package.sh` (new): builds the release app, checks it and packages the release archive with its checksum.
- `scripts/build.sh`: an optional `--disable-sandbox` argument, passed through to `swift build`.
- `.github/workflows/release.yml` (new): the tag-triggered release.
- `.gitignore`: `dist/`.
- `README.md`: the Install section.
- `CLAUDE.md`, as approved with the plan:
  - `scripts/package.sh` and the release command in Commands.
  - The project paragraph says it's distributed through the Homebrew tap, ad-hoc signed and not notarized.

In the new public repo `<handle>/homebrew-tap`:
- `Formula/kleio.rb` (new): the formula.
- `README.md` (new): the one-line install.

## Change surface

**`scripts/build.sh [debug|release] [--disable-sandbox]`.** `--disable-sandbox` goes to every `swift build` call. Homebrew's source builds need it, because SwiftPM's sandbox can't run inside Homebrew's. Without it, nothing changes.

**`scripts/package.sh`** takes no arguments. It reads the version from `CFBundleShortVersionString` in `resources/Info.plist`.
- It runs `scripts/build.sh release`. Then it fails with a message unless each of these holds:
  - `codesign --verify --deep --strict` passes on the app;
  - `Contents/Helpers/kleio` exists and is signed;
  - `lipo -archs` on both executables prints `arm64`;
  - their minimum macOS (`LC_BUILD_VERSION` minos) is 14.0.
- It writes `dist/kleio-<version>-arm64.tar.gz`. The archive holds one top-level folder, `kleio-<version>/`, containing `Kleio.app`, `skills/kleio/SKILL.md`, `LICENSE` and `README.md`. It has no AppleDouble or extended-attribute entries (`tar --no-mac-metadata`).
- It writes `dist/kleio-<version>-arm64.tar.gz.sha256` in `shasum -a 256` format.
- It prints the archive path, its sha256, and the download URL the formula will use: `https://github.com/<handle>/kleio/releases/download/v<version>/kleio-<version>-arm64.tar.gz`.

**`release.yml`:**
- Trigger: pushing a tag matching `v*`. Permissions: `contents: write`.
- Runs on `macos-15`, with `sudo xcode-select -s /Applications/Xcode_16.4.app`.
- Steps, in order. Any failure stops the run, so no release is created:
  1. `actions/checkout@v4`.
  2. `actions/setup-node@v4` with Node 24.
  3. The tag must equal `v` followed by `CFBundleShortVersionString`.
  4. `swift test`.
  5. `node --test 'web/test/**/*.test.js'`.
  6. `scripts/package.sh`.
  7. `gh release create <tag> dist/*`, titled "Kleio <version>", authenticated with `GH_TOKEN` set to the workflow token. The notes give the archive's URL and sha256, ready to paste into the formula.

**`Formula/kleio.rb`:**
- **Metadata:**
  - `desc "Read-only history viewer for Git"`
  - `homepage "https://github.com/<handle>/kleio"`
  - `url`: the release archive.
  - `sha256`
  - `license "MIT"`
  - `head "https://github.com/<handle>/kleio.git", branch: "main"`
- **Requirements:** `depends_on arch: :arm64` and `depends_on macos: :sonoma`.
- **Install:**
  - Stable installs from the archive.
  - `--HEAD` first checks for a Swift 6 toolchain: Command Line Tools 16 or later, or Xcode 16 or later. Otherwise it stops with a message pointing to `softwareupdate --list`. Then it runs `scripts/build.sh release --disable-sandbox`.
  - Both install the same layout:
    - `Kleio.app` in `prefix`;
    - `bin/kleio` as a symlink to `prefix/"Kleio.app/Contents/Helpers/kleio"`. The CLI finds its app by resolving that link.
    - `skills/` in `pkgshare`.
- **Caveats** cover:
  - Running `kleio [path]` in a repo.
  - Where the app is (`opt_prefix/Kleio.app`).
  - How to make it show in Spotlight and Launchpad. Check in this step which works: the app where Homebrew puts it, or a link in `~/Applications`.
  - Linking the skill: `ln -s <opt_pkgshare>/skills/kleio ~/.claude/skills/kleio`.
  - That the app isn't notarized and opens normally when installed this way.
- **Test:** bad usage of `bin/kleio` exits 2 and prints the usage text, without launching the app. `codesign --verify --deep --strict` passes on the installed app.

**README Install section,** placed above Build from source:
- `brew install <handle>/tap/kleio`. Requirements: Apple Silicon, macOS 14 or later.
- Don't download the release archive in a browser. macOS quarantines browser downloads and blocks the app.
- If `kleio` is on PATH twice (`scripts/install.sh`'s link and Homebrew's), the first in PATH wins. `which -a kleio` shows which.
- Updates: `brew upgrade kleio`.
- Source fallback: `brew install --HEAD <handle>/tap/kleio`, which needs Command Line Tools 16 or later.
- Linking the skill.
- Uninstall:
  - `brew uninstall kleio`
  - remove the skill link
  - optionally `defaults delete io.github.<handle>.kleio`

## Verification

1. `scripts/package.sh` locally. Then:
   - `tar -tzf` lists only the expected entries, with no `._` files.
   - In a copy extracted to the scratchpad, `codesign --verify --deep --strict` passes on the app, and `xattr -l` shows no `com.apple.quarantine`.
2. The user confirms the version, then the tag push. The release run goes green, and the release has the archive and its `.sha256`.
3. The user confirms creating `<handle>/homebrew-tap` and pushing the formula with the release's URL and sha256.
4. On this Mac:
   - `brew install <handle>/tap/kleio` succeeds.
   - `xattr -l "$(brew --prefix)/opt/kleio/Kleio.app"` shows no quarantine flag.
   - `codesign --verify --deep --strict` passes on the installed app.
   - `brew test kleio` passes.
   - `brew audit --strict --online <handle>/tap/kleio` is clean.
   - `which -a kleio` lists Homebrew's link.

   Don't use `spctl --assess`: it rejects every ad-hoc app, even though Gatekeeper only enforces that for quarantined ones.
5. Launch, asked first: `kleio .` opens the repo. Check the Spotlight and Launchpad caveat.
6. `brew uninstall kleio`, then `brew install --HEAD <handle>/tap/kleio` builds from source and passes the same checks.
