# Public release as Kleio — plan summary

## Goal

Rename gitview to Kleio, give it a brand, and publish it free and open source (MIT): a public GitHub repo and an install from a personal Homebrew tap that needs no Apple Developer account and no Xcode.

Runs after `cli-integration` has merged: that plan introduces most of the names the rename covers.

`<handle>` below is the user's GitHub login when step 1 runs (`gh api user -q .login`). A handle change must happen before step 1. The bundle ID built from it never changes after the first release, even if the handle does later.

## Scope

- **Rename** every identifier, using the names below. The product is described as "Kleio, a read-only history viewer for Git": the Git trademark policy allows "for Git" but not "Git" inside a product name.

  | What | From | To |
  |---|---|---|
  | App name (`CFBundleName`, menus, alerts, page title) | gitview | Kleio |
  | Package, app target and product, `CFBundleExecutable`, bundle | `gitview`, `gitview.app` | `Kleio`, `Kleio.app` |
  | CLI target, command, bundled helper | `gitview-cli`, `gitview`, `Contents/Helpers/gitview` | `kleio-cli`, `kleio`, `Contents/Helpers/kleio` |
  | Bundle ID, also the URL type name, the CLI's LaunchServices lookup and the Application Support folder | `local.gitview` | `io.github.<handle>.kleio` |
  | URL scheme: CLI handoff and in-WebView assets | `gitview://` | `kleio://` |
  | JS bridge handler, page global, mock prefs key prefix | `gitview` | `kleio` |
  | Skill folder and its link | `skills/gitview/`, `~/.claude/skills/gitview` | `skills/kleio/`, `~/.claude/skills/kleio` |
  | Launcher link, RepoBuilder temp-dir prefix, scripted fixture text | `gitview` | `kleio` |

  Completed plans (`log-viewer`, `cli-integration`) keep their text as records. `feature-plans/backlog.md` and any plan not yet executed are updated.
- **Branding:**
  - A logo mark and macOS app icon. Three concepts go on a local review page, and the user picks one.
  - A wordmark (mark plus "Kleio") in light and dark versions.
  - A small palette in `branding/README.md`.
  - Light and dark screenshots of the app.
- **Open-source readiness:**
  - An MIT `LICENSE`.
  - A rewritten README with a wordmark header and screenshots.
  - About panel links to the repo and GitHub Sponsors.
  - `.github/FUNDING.yml`.
- **Publishing:** a fresh public repo `<handle>/kleio`, carrying `main`'s history with author and committer emails rewritten to the GitHub no-reply address. The private `gitview` repo stays private and unchanged, as the archive.
- **Release and Homebrew:**
  - A packaging script.
  - A tag-triggered GitHub Actions release that builds, tests and attaches the archive.
  - A tap `<handle>/homebrew-tap` with formula `kleio`: a prebuilt download as the default, and a source build with `--HEAD`.
  - README install docs.

## Out of scope

- Mac App Store, Developer ID signing, notarization, paid tiers or license keys.
- Intel builds. Homebrew 7 moved Intel macOS to Tier 3, with removal on 2027-09-01.
- A Homebrew cask. Casks are quarantined and fail Gatekeeper without notarization.
- Submission to homebrew-core, which requires source builds and notability.
- A GitHub social preview image, a landing page, a demo GIF.
- Applying the brand palette to the app's UI.
- CI on pushes and pull requests, and automated tap bumps. The release workflow runs the tests itself.
- In-app update checks. `brew upgrade` covers updates.
- Migration code for stored prefs: the developer copies them once by hand (step 1).

## Approach

1. **Rename by rule, verified by search.** Step 1 renames every case of the names above. A final `git grep -i gitview` may match only completed plans.
2. **The icon is generated from SVG with what macOS ships.**
   - AppKit's `NSImage` renders SVG to PNG; this was checked on this Mac. A new dev-only executable target `make-icon`, like `make-fixtures`, renders the iconset sizes, and `iconutil` turns them into `resources/AppIcon.icns`.
   - The `.icns` is committed, so building the app needs no renderer.
   - SVG sources use only paths, shapes and gradients, which AppKit's renderer draws. No filters, masks or text.
3. **Install through a formula, not a cask.**
   - Homebrew doesn't quarantine what a formula installs, so the ad-hoc-signed app opens normally.
   - The formula downloads the release archive, so users need no build tools.
   - `--HEAD` builds from source with Command Line Tools 16 or later. CLT 16.4 was verified to build a clean `git archive` copy with `scripts/build.sh release`: arm64, minimum macOS 14.0, valid ad-hoc signature.
4. **Publish rewritten history to a new repo rather than flipping the private one.** GitHub keeps pull request #1's original commits reachable, so a rewrite pushed to the existing repo would still expose the Gmail address.
   - The rewrite runs with `git fast-export`/`fast-import` on a scratch clone and changes only email fields.
   - Every rewritten commit keeps its tree.

## Dependencies

- **Runtime:** none new.
- **Build:**
  - Xcode 16.4 (Swift 6.1) locally and in CI.
  - CLT 16 or later for `--HEAD` builds.
  - `iconutil` and `sips` ship with macOS.
- **CI:**
  - GitHub-hosted `macos-15` runner with Xcode 16.4, which matches the local toolchain.
  - `actions/checkout@v4`.
  - `actions/setup-node@v4` with Node 24 for the web tests.
  - The preinstalled `gh` to create the release.
- **Users:** Homebrew 7.x on Apple Silicon with macOS 14 or later.
- **Accounts the user sets up:**
  - GitHub Sponsors.
  - The public repos `kleio` and `homebrew-tap`.
  - GitHub's "Keep my email addresses private" setting.
- **Authorization:** approving this plan approves the `CLAUDE.md` edits its steps list.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| GitHub handle | `trenchrun`, the user's rename before step 1, read from the login when step 1 runs | — |
| Identity on the public project | Credited: the real author name stays in commits, and LICENSE names the user | Pseudonymous: step 4's rewrite also replaces the author name, and LICENSE names the handle |
| Trademark on "Kleio" | Proceed. An arts-documentation tool (kleio.com) uses the name in another field. No software tool or command conflict was found. USPTO and EUIPO weren't checked | A registered mark in software classes (9, 42): rename before step 4 |
| Plans written before this lands (`range-review`, `working-tree`) | Step 1's rename covers them | — |
| First public version | `CFBundleShortVersionString` when step 5 runs (0.1.0 today), tagged `v<version>` | — |
| Tap updates | Manual: the release notes give the url and sha256 for the formula | Frequent releases: a workflow job with a fine-grained token pushes the bump |
| CI runner | `macos-15` with Xcode 16.4 | The project moving to Xcode 26, or the image's retirement: `macos-26` |
| Prefs and Open Recent after the bundle ID change | Reset; step 1 gives the developer a `defaults export`/`import` one-liner | — |
| Dark screenshot | Launch with the `-AppleInterfaceStyle Dark` argument | If the window ignores it, the user switches the system appearance by hand |
| Wordmark letterforms | Chosen at the concept review: custom paths, or outlines of an OFL font (font file not committed) | — |
| Local working copy after publishing | A fresh clone at `~/Projects/kleio`. The old folder keeps the private repo as its remote | Keeping the old folder: re-point its remotes and reset `main` to the rewritten history |

## Risk and rollback

- **Read-only guarantee:** unchanged. No git command the app runs changes. The history rewrite runs on a scratch clone, never on the working repo.
- **Stored state:**
  - The new bundle ID means a new defaults domain. `prefs.global`, `prefs.repo.*` and Open Recent start empty.
  - The selection state file moves to the new Application Support folder. It's transient, so nothing is lost.
- **Developer machine:**
  - The installed `gitview.app`, `~/.local/bin/gitview` and the `gitview` skill links are left behind. Step 1 lists commands to remove them.
  - `kleio` can be on PATH twice: the `install.sh` link and Homebrew's. The first in PATH wins; the README says so.
- **URL scheme:** `gitview://` links stop working. Nothing depends on them.
- **Publishing can't be undone:**
  - Public content can be forked or cached, so the audits run before the push: no Gmail address in commit metadata, messages or files, no secrets, and ignored local files staying out.
  - Rollback is limited to making the repo private or deleting it.
- **Homebrew route:**
  - It relies on formula installs staying unquarantined, which holds in Homebrew 7.x. If that changes, users fall back to `--HEAD` or removing the quarantine flag by hand, or notarization ($99/year) becomes necessary.
  - Macs managed by MDM may block ad-hoc-signed apps whatever the install route.
- **Icon on macOS 26:** Tahoe wraps legacy icons that don't fill the standard rounded square. The icon is drawn to Apple's macOS icon grid. It can't be checked on this Mac (macOS 15) and should be checked on a Tahoe machine when one is available.
- **Rollback:**
  - Steps 1, 2, 3 and 5's repo changes: revert their commits.
  - Release: delete the GitHub release and tag.
  - Tap: remove the formula commit.

## Step index

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Rename to Kleio: package, targets, bundle, URL scheme, bridge, CLI, skill, scripts, fixtures, docs | `cli-integration` merged | `swift test`; `node --test`; fixtures regenerated; `build.sh` and `codesign --verify --deep --strict`; leftover `git grep`; launch (asked first) via `kleio` and `kleio://open` |
| 2 | Logo and app icon: three concepts, the chosen mark, icon and wordmarks in `branding/`, the `make-icon` target, `AppIcon.icns` in the bundle | 1 | Concept review page (user picks one); `iconutil` round-trip and sizes; `build.sh` and `codesign`; launch (asked first): Dock, Finder, About |
| 3 | Open-source readiness: MIT license, About panel links, `FUNDING.yml`, README with wordmark header and screenshots | 2 | `swift test` and `build.sh`; launch (asked first): About panel and screenshot capture; screenshot and README review |
| 4 | Publish (run attended): rewritten history pushed to the fresh public repo, local working copy switched | 3 | Rewrite audit: same commit count and trees, no Gmail address in metadata, messages or files; push confirmed by the user; public repo page checked |
| 5 | Release pipeline and Homebrew tap (run attended): `package.sh`, `build.sh` sandbox flag, release workflow, formula, install docs, first release | 4 | `package.sh` locally (archive contents, signature, no quarantine, arm64, minimum macOS 14); green release run; `brew install` from the tap: no quarantine, `codesign --verify`, `brew test`, `brew audit`; `--HEAD` build; launch (asked first) via `kleio .` |
