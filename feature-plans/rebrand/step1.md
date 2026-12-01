# Step 1: Rename to Heres

## Goal

Every gitview identifier takes the Heres name. The package, targets, bundle, bundle ID, URL scheme, bridge, CLI, skill, scripts, fixtures and docs all change. The app builds, tests pass and the CLI opens the app under the new names.

**Before starting:**
- `cli-integration` has merged into `main` and its worktree is gone.

## Files affected

The list reflects `main` after `cli-integration`. The leftover search in Verification finds anything else. Nearly every change is a one-line rename found by search: no logic changes beyond `AppIdentity`.

- `Package.swift`: the package and the app product and target `Heres`, the CLI target `heres-cli`, and test-target dependencies to match.
- `Sources/gitview/` → `Sources/Heres/` (moved with `git mv`):
  - `Bridge.swift`: the message handler name.
  - `SchemeHandler.swift`: the scheme.
  - `MainMenu.swift`: the app menu titles.
  - `AppDelegate.swift`: the alert text and the launch-argument comment.
  - `WebView.swift`: its doc comment.
- `Sources/gitview-cli/` → `Sources/heres-cli/` (moved): `CLI.swift` changes the command name in usage and errors, the helper name and the app lookup.
- `Tests/CLITests/CLITests.swift`: `@testable import heres_cli` and the expected strings.
- `Sources/GitCore/AppIdentity.swift` (new): the bundle ID and URL scheme, defined once.
- `Sources/GitCore/OpenTarget.swift` and `SelectionSnapshot.swift`: use `AppIdentity`. `Tests/GitCoreTests/OpenTargetTests.swift` and `SelectionSnapshotTests.swift` change their expected strings.
- `Tests/GitCoreTests/AppIdentityTests.swift` (new): `resources/Info.plist` agrees with `AppIdentity`.
- `Sources/GitCore/BridgeReply.swift`: the bare-repository message.
- `Sources/RepoBuilder/RepoBuilder.swift`: the temp-dir prefix. `ScriptedRepo.swift`: the README text.
- `web/test/fixtures/*`: regenerated.
- `resources/Info.plist`: name, executable, bundle ID, URL type name and scheme.
- `web/js/bridge.js`: the handler, the page global, the mock prefs key prefix and the no-bridge message. `web/test/bridge.test.js`: the same names.
- `web/index.html`: the page title.
- `scripts/build.sh`: product names, bundle path, helper path. `scripts/install.sh`: installed app path, launcher link, skill link names.
- `skills/gitview/` → `skills/heres/` (moved): `SKILL.md` changes its name, commands and app name.
- `README.md`: names and commands.
- `CLAUDE.md`, as approved with the plan:
  - The project paragraph's name.
  - Commands.
  - Architecture paths: `Sources/Heres`, `Sources/heres-cli`, `skills/heres/`, the `heres://` scheme.
  - The launch rule's examples: `open build/Heres.app`, `heres`.
- `feature-plans/backlog.md`: CLI flags and commands. Any plan not yet executed changes the same way. Completed plans keep their text.

## Change surface

**Names:**

| What | From | To |
|---|---|---|
| App name (`CFBundleName`, menus "About/Hide/Quit Heres", alerts, page title) | gitview | Heres |
| Package, app product and target, `CFBundleExecutable` | `gitview` | `Heres` |
| App bundle | `gitview.app` | `Heres.app` |
| CLI target, module, command, helper | `gitview-cli`, `gitview_cli`, `gitview`, `Contents/Helpers/gitview` | `heres-cli`, `heres_cli`, `heres`, `Contents/Helpers/heres` |
| Bundle ID: `CFBundleIdentifier`, `CFBundleURLName`, the CLI's LaunchServices fallback, the Application Support folder | `local.gitview` | `io.github.trenchrun.heres` |
| URL scheme: `CFBundleURLSchemes`, `OpenTarget`, the in-WebView asset scheme | `gitview` | `heres` |
| Bridge: `webkit.messageHandlers.<name>`, `window.<name>.onEvent` | `gitview` | `heres` |
| Mock prefs key (browser `localStorage`) | `gitview.mock.<set>.prefs` | `heres.mock.<set>.prefs` |
| Skill folder and links | `skills/gitview/`, `~/.claude/skills/gitview` (and under `$CLAUDE_CONFIG_DIR`) | `skills/heres/`, `~/.claude/skills/heres` |
| Launcher link | `~/.local/bin/gitview` | `~/.local/bin/heres` |
| RepoBuilder temp dirs | `gitview-<uuid>` | `heres-<uuid>` |

User-facing text that describes the product says "Heres, a history viewer for Git". "Git" never appears inside the product name. The name is always written "Heres", never "Here's".

**`AppIdentity`** holds the values the app, the CLI and the tests must agree on:

```swift
/// Identifiers shared by the app bundle, the CLI and the handoff URL.
public enum AppIdentity {
    public static let bundleID: String   // "io.github.trenchrun.heres"
    public static let urlScheme: String  // "heres"
}

let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: AppIdentity.bundleID)  // the CLI's fallback lookup
```

`OpenTarget`, `SelectionSnapshot`'s location, the CLI's LaunchServices fallback and `SchemeHandler.scheme` read these constants. They don't repeat the literals. `AppIdentityTests` reads `resources/Info.plist` through a `#filePath`-relative path. It checks that `CFBundleIdentifier` and `CFBundleURLName` equal `bundleID`, and that `CFBundleURLSchemes` holds `urlScheme`.

**Stored state:**
- Pref keys are unchanged: `prefs.global`, `prefs.repo.<root>`. They move to the new bundle ID's defaults domain, so they start empty.
- Open Recent starts empty too.
- Old mock keys in the browser are ignored.
- No migration code. The developer copies prefs once, with both apps quit:

  ```
  defaults export local.gitview - | defaults import io.github.trenchrun.heres -
  ```

**Fixtures:** `ScriptedRepo`'s README reads "The history the Heres fixtures are recorded from."
- `swift run make-fixtures` re-records them, which changes the scripted commits' hashes.
- Tests find commits by subject. Update any test or doc that quotes a scripted hash.

**Cleanup on the developer's machine.** The user runs these, or approves them first. They remove what the old install left behind:
- `~/Applications/gitview.app`
- the `~/.local/bin/gitview` link
- the `gitview` skill links in `~/.claude/skills/` and `$CLAUDE_CONFIG_DIR/skills/`
- optionally the `local.gitview` defaults domain, after the copy above

Then run `scripts/install.sh`.

## Verification

- `swift test`, including `AppIdentityTests` and the renamed CLI and OpenTarget tests.
- `swift run make-fixtures`, then `node --test 'web/test/**/*.test.js'`.
- `scripts/build.sh release` produces `build/Heres.app` with `Contents/MacOS/Heres` and `Contents/Helpers/heres`. Then:
  - `codesign --verify --deep --strict build/Heres.app` passes.
  - `plutil -extract CFBundleIdentifier raw build/Heres.app/Contents/Info.plist` prints `io.github.trenchrun.heres`.
- Mock mode (`scripts/dev.sh`): the page title is Heres and the mock bridge works on the recorded fixtures.
- Leftover search. It prints nothing:

  ```
  git grep -n -i gitview -- . ':!feature-plans/log-viewer' ':!feature-plans/cli-integration' ':!feature-plans/fetch-pull' \
    ':!feature-plans/rebrand' ':!feature-plans/public-release'
  ```

- Launch, asked first, after `scripts/install.sh`:
  - `heres .` opens this repo.
  - `heres --commit HEAD~1 .` selects that commit.
  - `open 'heres://open?repo=<abs path>&commit=<full hash>'` selects it.
  - `heres selection` prints the open window's selection.
  - The app menu reads "About Heres", and About shows Heres.
