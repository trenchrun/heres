# Rebrand as Heres — plan summary

## Goal

Rename gitview to Heres, give it a brand, and make the repo ready to open source (MIT). The work stays in the private repo; `public-release` publishes it.

Runs after `cli-integration` has merged: that plan introduces most of the names the rename covers.

The GitHub handle is `trenchrun`. The bundle ID built from it never changes after the first release, even if the handle does later.

## Scope

- **Rename** every identifier, using the names below. The product is described as "Heres, a history viewer for Git": the Git trademark policy allows "for Git" but not "Git" inside a product name. The name is always written "Heres", never "Here's".

  | What | From | To |
  |---|---|---|
  | App name (`CFBundleName`, menus, alerts, page title) | gitview | Heres |
  | Package, app target and product, `CFBundleExecutable`, bundle | `gitview`, `gitview.app` | `Heres`, `Heres.app` |
  | CLI target, command, bundled helper | `gitview-cli`, `gitview`, `Contents/Helpers/gitview` | `heres-cli`, `heres`, `Contents/Helpers/heres` |
  | Bundle ID, also the URL type name, the CLI's LaunchServices lookup and the Application Support folder | `local.gitview` | `io.github.trenchrun.heres` |
  | URL scheme: CLI handoff and in-WebView assets | `gitview://` | `heres://` |
  | JS bridge handler, page global, mock prefs key prefix | `gitview` | `heres` |
  | Skill folder and its link | `skills/gitview/`, `~/.claude/skills/gitview` | `skills/heres/`, `~/.claude/skills/heres` |
  | Launcher link, RepoBuilder temp-dir prefix, scripted fixture text | `gitview` | `heres` |

  Completed plans (`log-viewer`, `cli-integration`, `fetch-pull`) keep their text as records. `feature-plans/backlog.md` and any plan not yet executed are updated.
- **Branding:**
  - A logo mark and macOS app icon. Three concepts go on a local review page, and the user picks one.
  - A wordmark (mark plus "Heres") in light and dark versions.
  - A small palette in `branding/README.md`.
  - Light and dark screenshots of the app.
- **Open-source readiness:**
  - An MIT `LICENSE`.
  - A rewritten README with a wordmark header and screenshots.
  - About panel links to the repo and GitHub Sponsors.
  - `.github/FUNDING.yml`.

## Out of scope

- Publishing the repo, the release pipeline and the Homebrew tap: `public-release`.
- Applying the brand palette to the app's UI.
- Migration code for stored prefs: the developer copies them once by hand (step 1).

## Approach

1. **Rename by rule, verified by search.** Step 1 renames every case of the names above. A final `git grep -i gitview` may match only completed plans and `public-release`, which names the private repo.
2. **The icon is generated from SVG with what macOS ships.**
   - AppKit's `NSImage` renders SVG to PNG; this was checked on this Mac. A new dev-only executable target `make-icon`, like `make-fixtures`, renders the iconset sizes, and `iconutil` turns them into `resources/AppIcon.icns`.
   - The `.icns` is committed, so building the app needs no renderer.
   - SVG sources use only paths, shapes and gradients, which AppKit's renderer draws. No filters, masks or text.

## Dependencies

- **Runtime:** none new.
- **Build:**
  - Xcode 16.4 (Swift 6.1).
  - `iconutil` and `sips` ship with macOS.
- **Accounts the user sets up:** GitHub Sponsors, applied for before step 3.
- **Authorization:** approving this plan approves the `CLAUDE.md` edits its steps list.

## Open questions and defaults

| Question | Default | What would change it |
|---|---|---|
| Identity on the public project | Credited: LICENSE and the bundle copyright name the user. It's settled before step 3, because the LICENSE stays in history | Pseudonymous: they name the handle, and `public-release`'s rewrite also replaces the author name |
| Trademark on "Heres" | Proceed. No live mark in software classes was found: the US filings HERES (handbags) and HERESWARE (class 9) were abandoned in 2019, and an EU application covers wine. The name is free on npm, PyPI, crates.io and Homebrew. Checked through aggregator sites; `public-release` has the user check USPTO and EUIPO directly before publishing | A registered mark in software classes (9, 42): rename before publishing |
| Plans written before this lands (`range-review`, `working-tree`) | Step 1's rename covers them | — |
| Prefs and Open Recent after the bundle ID change | Reset; step 1 gives the developer a `defaults export`/`import` one-liner | — |
| Dark screenshot | Launch with the `-AppleInterfaceStyle Dark` argument | If the window ignores it, the user switches the system appearance by hand |
| Wordmark letterforms | Chosen at the concept review: custom paths, or outlines of an OFL font (font file not committed) | — |

## Risk and rollback

- **What the app writes:** unchanged. No git command the app runs changes.
- **Stored state:**
  - The new bundle ID means a new defaults domain. `prefs.global`, `prefs.repo.*` and Open Recent start empty.
  - The selection state file moves to the new Application Support folder. It's transient, so nothing is lost.
- **Developer machine:** the installed `gitview.app`, `~/.local/bin/gitview` and the `gitview` skill links are left behind. Step 1 lists commands to remove them.
- **URL scheme:** `gitview://` links stop working. Nothing depends on them.
- **About panel links** point at the public repo and the Sponsors page, which don't exist until `public-release` and Sponsors approval.
- **Icon on macOS 26:** Tahoe wraps legacy icons that don't fill the standard rounded square. The icon is drawn to Apple's macOS icon grid. It can't be checked on this Mac (macOS 15) and should be checked on a Tahoe machine when one is available.
- **Rollback:** revert each step's commits.

## Step index

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Rename to Heres: package, targets, bundle, URL scheme, bridge, CLI, skill, scripts, fixtures, docs | `cli-integration` merged | `swift test`; `node --test`; fixtures regenerated; `build.sh` and `codesign --verify --deep --strict`; leftover `git grep`; launch (asked first) via `heres` and `heres://open` |
| 2 | Logo and app icon: three concepts, the chosen mark, icon and wordmarks in `branding/`, the `make-icon` target, `AppIcon.icns` in the bundle | 1 | Concept review page (user picks one); `iconutil` round-trip and sizes; `build.sh` and `codesign`; launch (asked first): Dock, Finder, About |
| 3 | Open-source readiness: MIT license, About panel links, `FUNDING.yml`, README with wordmark header and screenshots | 2 | `swift test` and `build.sh`; launch (asked first): About panel and screenshot capture; screenshot and README review |
