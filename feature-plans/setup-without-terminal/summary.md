# Setup without a terminal — plan summary

## Goal

Someone who doesn't program sets Heres up without a terminal. At first launch, a setup assistant asks for the mode. It then checks for git and explains Apple's installer when git is missing, and connects Claude Code to Heres with one button. Its words and steps follow the chosen mode. Settings keeps the same controls. Heres also keeps itself up to date: it checks GitHub Releases and installs a new version in place.

This is step 2.7, `setup-without-terminal`, of [the roadmap's Modes](../../docs/modes-roadmap.md#order). The roadmap's release criterion is the test: hand the download to someone who doesn't program and watch them set it up without help. It builds on:

- [`agent-plugin`](../agent-plugin/summary.md): the plugin in the app, the marketplace and its `command` source;
- [`modes`](../modes/summary.md): the first launch, the mode question and the Settings page;
- [`timeline`](../timeline/summary.md): the two vocabularies, git terms and plain words;
- [`release-automation`](../release-automation/summary.md): the release and its assets.

## Scope

- **Branch.** Planned, run and landed on `modes`, like every Modes plan.
- **Git check.** On a Mac without Apple's developer tools, `/usr/bin/git` is a stub that opens Apple's Command Line Tools installer. Heres finds out whether the stub has a real git behind it by checking files, without running it:
  - Homebrew's git is found as today.
  - `/usr/bin/git` counts only when the developer folder it uses holds an executable `usr/bin/git`. That folder is `DEVELOPER_DIR` when set, else the target of `/var/db/xcode_select_link`, else Xcode's or the Command Line Tools' default folder.
  - Otherwise git is missing, a new error that Heres shows instead of running the stub. Its message says Heres needs Apple's Command Line Developer Tools, which include git.
  - So Apple's dialog only ever opens from Heres' own Install button. Opening a folder while git is missing shows an alert with Install Command Line Tools…. The `heres` command prints the message with `xcode-select --install`.
- **Installing the tools.** Install Command Line Tools… runs `/usr/bin/xcode-select --install`, which opens Apple's dialog.
  - Heres first says what the dialog asks: click Install, agree to the license, and wait while macOS downloads the tools. Xcode isn't needed.
  - It then shows "Waiting for Apple's installer" and checks for git every 3 seconds while the page shows it. "Git is ready" follows once the tools' git exists.
  - Cancelling Apple's dialog sends no signal. The button stays, to open it again.
- **Location.** Heres refuses Connect to Claude and installing updates when it runs from a place that won't stay: a translocated path (`/AppTranslocation/` in its path), or a read-only volume such as its disk image. In that case the assistant and Settings say: quit Heres, drag it to Applications and open it from there.
- **The plugin runs the app it was installed from.**
  - The marketplace entry uses Claude Code's `link` mode. The installed plugin is then a set of links into `Heres.app/Contents/Resources/plugin`.
  - Its command is `PATH="$PATH:/Applications/Heres.app/Contents/Helpers:$HOME/Applications/Heres.app/Contents/Helpers" heres plugin path`. It works where Claude Code's PATH lacks `heres`, as in the Claude desktop app.
  - `hook.sh` and `mcp.sh` follow their links to the app and run its `Contents/Helpers/heres`. Outside an app they run `heres` from PATH. With neither, they print an error naming the folder.
  - Claude Code has every existing install accept the changed command once, with `claude plugin update heres@heres` or Heres' Reconnect. Until then, those copies keep running `heres` from PATH and stop updating.
- **Connect to Claude.**
  - **Finding Claude Code.** Heres looks for `claude` at `~/.local/bin/claude`, `/opt/homebrew/bin/claude`, `/usr/local/bin/claude` and `~/.claude/local/claude`.
  - **Status.** It reads the status with `claude plugin list --json`, from the user-scope `heres@heres` entry:

    | Status | Shows |
    |---|---|
    | Not found | the message to paste, below |
    | Not connected | Connect… |
    | Disabled | Connect…, which enables it |
    | Connected | its version, and Reconnect… |
    | Failed | Claude Code's message, and Try Again |

  - **Before changing anything,** a sheet says what will change, and Connect or Cancel answers it:
    - Claude Code adds the `heres` marketplace from GitHub (`trenchrun/heres`), when it isn't added yet.
    - It installs the Heres plugin for all projects.
    - It runs the plugin's command, shown in full, which links the plugin to this copy of Heres.
    - Each new Claude Code session then gets Heres' skill, commands, hooks and tools.
    - Heres changes nothing else.
  - **What it runs.** It runs `claude plugin …` with `--json`, from the home folder, with this app's `Contents/Helpers` first on PATH.
  - **Accepting the command.** Claude Code refuses the command first and reports it with its sha256. Heres accepts it with `--accept-command <sha256>`, and only when it is exactly the command the sheet showed. Any other command stops with an error that names it.
  - **Reconnect** runs `claude plugin update`, accepting the same way. A copy installed before link mode needs it.
  - **The message to paste.** Without a `claude` executable, Heres offers Copy Message: a message for a Claude Code session, which asks the agent to run the install with this app's `Contents/Helpers` on PATH and `--yes`. The user approves the command in Claude.
- **The setup assistant,** a window that opens at launch for a first launch (no settings file), while no mode is chosen, or while git is missing, and from Heres ▸ Setup Assistant… at any time. It replaces the Settings window's first-launch question and introduction. While it shows, launch shows no Open panel.
  - **Steps,** each shown only when it applies:

    | Step | Shown |
    |---|---|
    | Mode | while no mode is chosen: today's question |
    | Location | while Heres runs from a place that won't stay |
    | Git | while git is missing |
    | Claude Code | when the assistant opened for a first launch, a mode choice or from the menu |
    | Done | after Claude Code: Open Folder…, Close, and the switch for automatic update checks |

  - **Presentation follows the chosen mode's Words tool.** Plain words go with Product's default, git terms with Engineering's:

    | Step | Git terms | Plain words |
    |---|---|---|
    | Git | git, the Command Line Tools, and Homebrew's git as the other way | "Heres needs a free download from Apple to read your folder's history", what the dialog asks and how long it takes |
    | Claude Code | Connect…, and the terminal command with Copy | Connect…, as "lets Claude read your comments and show what it's doing in Heres" |
    | Done | Open Repository…, and the command that links `heres` into `~/.local/bin`, with Copy | Open Your Project Folder…, and where Settings is |

  - **Closing.** Closing before a mode is chosen asks again at the next launch, as today. Closing later skips the rest: Settings has the same controls.
- **Settings' Setup section,** first on the page: rows for Git, Claude Code and Updates, and for where Heres runs from when that won't stay, with the assistant's controls. It uses the vocabulary of the app's default mode.
- **Update check.**
  - **The feed:** `GET https://api.github.com/repos/trenchrun/heres/releases/latest`. From it Heres reads the tag `v<major>.<minor>.<patch>`, the release page, and the assets `heres-<version>-arm64.tar.gz`, `.tar.gz.sha256` and `.dmg`.
  - **Automatic checks** run at launch and every 24 hours, while the switch is on (the default) and Heres can update itself. A newer version opens the update window, once per version unless the user chose Later.
  - **Heres ▸ Check for Updates…** checks at any time and shows every outcome, such as "Heres 0.5.0 is the latest version."
  - **The update window** names both versions and links the release notes. Its buttons are Install and Relaunch, Later and Skip This Version. During the install it shows the download's progress, with Cancel.
  - **Heres can't update itself** in these cases. Each turns automatic checks off and has the manual check say why:
    - Homebrew installed it: a `Caskroom/heres/<version>/Heres.app` link to the running app. The check says `brew upgrade heres`, with Copy.
    - It isn't signed with a Developer ID (ad hoc builds).
    - It runs from a place that won't stay.
    - The user can't write its folder.

    Every case except Homebrew offers Download…, which opens the disk image's address in the browser.
- **Installing in place:**
  1. Download the `.sha256` and the `.tar.gz` into a staging folder on the app's volume, and check the archive's SHA-256.
  2. Extract the archive with `/usr/bin/tar`. It holds `heres-<version>/Heres.app`.
  3. Verify the new app. Its signature must satisfy `anchor apple generic`, the bundle identifier, and the running app's Developer ID team. Its version must equal the release's, above the running one.
  4. Ask about unsent comments, as Quit does. Then swap the bundles atomically.
  5. Quit, and after Quit's cleanup open the new app as a new instance.

  A failure before the swap leaves the app as it was and offers Download….
- **Stored data:** `UserDefaults` keys `checksForUpdates` (absent means on), `lastUpdateCheck` and `skippedUpdateVersion`.
- **`HERES_UPDATE_FEED`** in Heres' environment replaces the feed's address, for tests. With a file feed, its assets may be files. Otherwise they must be https.
- **Docs:**
  - README: Install and Download, Works with Claude Code, and Privacy, which names the update check;
  - `docs/install.md`: Download and Updating;
  - `docs/claude-code.md`: link mode, PATH no longer needed, Connect to Claude, and accepting the changed command;
  - `docs/settings.md`: the Setup section and the assistant;
  - `docs/development.md`: the mock parameters, `HERES_UPDATE_FEED`, and the update test with a Developer ID;
  - `CLAUDE.md`: the Architecture lines, and the rules on programs and network besides git;
  - `docs/modes-roadmap.md`: Open's first test, when step 4 runs it.

  Approving this plan approves the `CLAUDE.md` edits.

## Out of scope

- `Heres.mcpb` and Claude chat: `agents-outside-cli`.
- **Git:** bundling it, installing the Command Line Tools without Apple's dialog (`softwareupdate` needs an administrator), and a git version check. Apple's git on macOS 14 is 2.37 or later.
- Linking the `heres` command into PATH from the app. The git-terms Done step shows the command.
- **Updates:**
  - updating a Homebrew install, which stays Homebrew's;
  - asking for an administrator to replace an app the user can't write;
  - delta updates, prereleases and channels;
  - Sparkle.
- Moving Heres to Applications for the user.
- **Claude Code beyond the default setup:** installs at other places, such as npm under nvm, which get the message to paste; and `CLAUDE_CONFIG_DIR`, which an app opened from the Dock doesn't see.
- Cowork and cloud sessions.
- Saying the desktop app's Code tab is supported, before Open's first test passes.

## Approach

- **GitCore** decides whether git is found by checking files alone, so the CLI, the hook and the app share the rule. It gains no command.
- **The app runs other programs** with Foundation's `Process`, never a shell: `xcode-select --install`, the user's `claude`, and `/usr/bin/tar`.
  - `ClaudeCode` builds the `claude plugin` runs, and parses each run's last stdout line, a JSON result.
  - `Updates` reads the feed and decides whether and when Heres checks.
  - `UpdateInstaller` downloads, verifies, swaps and relaunches.
  - `UpdateWindowController` shows the update window.
- **`SettingsBridge` serves both pages,** Settings and the assistant. It answers new request kinds: `setup`, `claudeStatus`, `installGitTools`, `connectClaude`, `copyText`, `setUpdateCheck`, `checkForUpdates`, `openFolder` and `closeSetup`. It finds the window for a sheet from the message's web view.
- **Web:**
  - `setup-model.js` is pure: the rows, the assistant's steps, and their texts in both vocabularies.
  - `setup-view.js` renders the rows for both pages.
  - `setup.html`, `setup.js` and `setup-assistant-view.js` are the assistant, and `SetupWindowController` its window.
  - The mode question moves from Settings to the assistant.
- **Contracts** are in the steps:
  - the `setup` and `claudeStatus` replies;
  - the `claude plugin` runs and their JSON;
  - the feed's fields;
  - the `UserDefaults` keys;
  - the install algorithm.

## Dependencies

- **None added.** Swift tools 6.0 (Swift 6 language mode), macOS 14, Node 24, and git ≥ 2.36 at runtime, unchanged.
- **System frameworks:** Security (`SecStaticCodeCheckValidityWithErrors`, `SecCodeCopySigningInformation`), CryptoKit (`SHA256`), `URLSession`, and `NSWorkspace.openApplication(at:configuration:)` with `createsNewApplicationInstance`.
- **System programs:** `/usr/bin/xcode-select` and `/usr/bin/tar`.
- **Claude Code 2.1.292 or later** for Connect: `install --marketplace` with `--json`. A failed run shows Claude Code's own message.

Facts from Claude Code 2.1.346's help and its documentation (`plugins/marketplace-reference`, `plugins/loading`, `plugins/host-marketplace`, `plugins/cli-reference`, `desktop`), and a run on a scratch `CLAUDE_CONFIG_DIR`:

- **A `command` source:**
  - It takes `command` (printable ASCII, at most 500 characters, no run of 4 spaces), `timeout` and `mode`.
  - It runs through `/bin/sh` from the home folder, with the caller's PATH.
  - It re-runs on install and update, and once per session in the background.
  - A changed command or mode waits for the user's acceptance, and the background runs stop until then.
- **Link mode** fills the cache entry with a link per top-level entry of the printed folder. `${CLAUDE_PLUGIN_ROOT}` is the cache entry. The version comes from the printed path and its entries, so an app updated at the same path keeps its version and loads the new files.
- **`install --json` without acceptance** prints, as its last line, `{"command":"install","outcome":"failed","failureCode":"command_source_refused","shownCommand":{"command","mode","sha256",…},…}`, and exits 1.
  - It still adds a `--marketplace` source to the user's settings.
  - Success is `"outcome":"ok"`, exit 0.
  - A `heres` marketplace from another source fails with `"failureCode":"declared"`. So Heres installs `heres@heres` from an existing `heres` marketplace.
- **The desktop app's Code tab** reads the same user settings and plugins as the CLI, and runs hooks. Its own Claude Code copy's path and the PATH its hooks get aren't documented.
- **Claude Code refuses Apple's stub git,** and cloning a GitHub marketplace needs git. So the Git step comes before Claude Code.
- **macOS:**
  - `xcode-select -p` and file checks don't open Apple's dialog. Only `--install` does, besides running the stub.
  - Apple offers no supported way to detect translocation, so the path check is a heuristic.
- **GitHub:**
  - `releases/latest` excludes drafts and prereleases, and answers 404 without a release.
  - The unauthenticated limit is 60 requests an hour.
  - Heres sends `User-Agent`, `Accept: application/vnd.github+json` and `X-GitHub-Api-Version: 2022-11-28`.

## Open questions and defaults

| Question | Default, and why | What would change it |
|---|---|---|
| Does the plugin work in the desktop app's Code tab (Open's first test)? | Connect installs at user scope, which the Code tab reads. Step 4 runs the test when the Claude desktop app is installed (asked first, on the user's own Claude config), records the result in the roadmap, and the docs claim support only if it passes | A failure: the docs say the Code tab isn't supported yet, and `agents-outside-cli` takes it up |
| Does `claude plugin install --yes`, run by an agent inside a session, install? | Assumed for the message to paste. Step 4 runs it from a Claude Code session's Bash on a scratch `CLAUDE_CONFIG_DIR` | It refuses: the step stops and asks, and the message falls back to the terminal command |
| `xcode-select --install`'s exit status and output on a fresh Mac | Not documented. Heres treats a run as a request unless stderr says no install could be requested, then checks files | — |
| A developer folder that holds git while the stub still fails, as when Xcode's license isn't accepted | Shown as git's error, as today | Users hitting it: an explanation for that error |
| Automatic checks for builds that can't update themselves | Off. The manual check explains why | — |
| Trust in a downloaded update | The running app's Developer ID team, the bundle identifier, a valid strict signature, and a higher version. Downloads carry no quarantine, so Gatekeeper doesn't assess them, as with Sparkle | — |
| Relaunch | `NSWorkspace` opens the new app as a new instance after Quit's cleanup, waiting up to 5 seconds for the request | A relaunch that doesn't happen: a helper that waits for the old process |
| Skip This Version | Stored. The manual check still shows that version | — |
| Existing plugin installs after the switch to link mode | The release notes and `docs/claude-code.md` give `claude plugin update heres@heres`. Settings' Reconnect does it | — |
| `claude` at other places | The message to paste | Users with npm installs: read the login shell's PATH |

## Risk and rollback

- **Blast radius:**
  - GitCore's git lookup, used by the app, the CLI and the hook;
  - the plugin's scripts and its marketplace entry, behind every agent integration;
  - the first launch and the Settings page;
  - a new window, menu item and update window;
  - the app bundle, which the installer replaces.
- **Read-only guarantee:** unchanged. No git command is added, and no git command runs while git is missing.
- **New writes:**
  - **Claude Code's configuration,** through its own CLI, only after Connect's sheet: its user settings, which gain the marketplace and the enabled plugin, and its plugin cache.
  - **The app bundle,** replaced only from Install and Relaunch, after verification. The staging folder is removed after a failure or Cancel.
  - **`UserDefaults`:** three new keys, which older versions ignore.
  - `modes.json` and `settings.json` don't change.
- **Network besides git:** GitHub's API and release downloads, from automatic checks while the switch is on, and from the manual check.
- **What could break:**
  - **The scripts' lookup breaks agents:** status, Sends and tools. Tests run the scripts through a linked fake app, and step 2 installs the built app's plugin on a scratch `CLAUDE_CONFIG_DIR` and runs a linked script with a bare PATH.
  - **A moved or deleted app** leaves the links dangling. The scripts' error names the folder, and Reconnect relinks.
  - **A broken update:** verification comes before the atomic swap, and any failure leaves the installed app. A bug in the updater can still strand users on its version, who then update from the disk image. Step 9 updates one locally signed build to another end to end.
  - **Installing foreign code:** the team pin and the bundle identifier refuse it, and the version check refuses downgrades, from a tampered feed or `HERES_UPDATE_FEED` alike.
  - **The first launch:** the assistant replaces Settings' first-launch question. The launch rule is a tested function, and step 5's mock review walks each path, since a real first launch would need the user's Application Support folder moved aside.
  - **An unexpected command from the marketplace:** Heres accepts only the command its sheet showed.
- **Rollback:**
  - Revert the steps' commits on `modes`, or don't merge `modes`.
  - Users who accepted the link-mode command accept the earlier one again with `claude plugin update heres@heres`.
  - The `UserDefaults` keys are ignored by earlier versions, and `defaults delete io.github.trenchrun.heres checksForUpdates` and the others remove them.

## Step index

Expected size: about 4,800 lines including tests.

| # | Step | Depends on | Verified by |
|---|---|---|---|
| 1 | Git check: `DeveloperTools` and `GitLocator`, the `developerToolsMissing` error and its messages; `CLAUDE.md`'s GitCore line | — | `swift test` (each folder rule, Homebrew first, the stub refused without tools, the error, its reply and the CLI's message) |
| 2 | The plugin runs its own app: link mode and the command in the marketplace, `heres.sh`, `hook.sh` and `mcp.sh`; `docs/claude-code.md`, `docs/install.md`, README | — | `swift test` (scripts through a linked fake app, from PATH, with neither; the marketplace entry); `scripts/build.sh debug` and `codesign --verify`; `claude plugin validate`; the built app's plugin installed on a scratch `CLAUDE_CONFIG_DIR`, its links, and a linked script with a bare PATH |
| 3 | Setup in the app: `ClaudeCode`, `AppLocation`, `GitToolsInstaller`, Connect's sheet, the Settings request kinds and replies, the git alert's Install; `CLAUDE.md`'s Heres line and rules | 1, 2 | `swift test` (`ClaudeCode` on a scripted runner: statuses, plan, install, accept, a different command, failures; the process runner on a stub `claude`; the checks; the requests' decoding; the bridge's replies); `scripts/build.sh debug` |
| 4 | Settings' Setup section: `setup-model.js` and `setup-view.js` with the Location, Git and Claude Code rows, `modeWords`, the mock setup kinds; `docs/settings.md`, `docs/development.md`, `docs/claude-code.md`, README | 3 | `node --test`; mock-mode review of `settings.html?mock` in each git, location and Claude state and both vocabularies; asked first: a launch on a scratch `CLAUDE_CONFIG_DIR` that connects; the message to paste from a session's Bash; Open's first test when the desktop app is installed |
| 5 | The setup assistant page: `setup.html`, `setup.js`, `setupSteps`, `setup-assistant-view.js`, its texts and mock; `docs/development.md` | 4 | `node --test` (steps for each reason and state, texts in both vocabularies); mock-mode review of `setup.html?mock` for a first launch in each mode, missing git, the location, each Claude state and the menu |
| 6 | The assistant in the app: `SetupReason`, `SetupWindowController`, the launch rule, Heres ▸ Setup Assistant…, Settings without its first-launch question and introduction; `docs/settings.md`, README, `CLAUDE.md` | 5 | `swift test` (the launch rule); `node --test`; mock-mode review of `settings.html?mock`; `scripts/build.sh debug`; asked first: one launch, opening the assistant from the menu through to Done |
| 7 | Update check: `AppVersion`, `Release`, `Eligibility`, `UpdateChecker` and its keys, the update window with Download…, Check for Updates…; README's Privacy, `docs/install.md`, `docs/development.md`, `CLAUDE.md` | 3 | `swift test` (feed parsing and refusals, version order, eligibility on temporary folders, the schedule, the statuses); `scripts/build.sh debug`; asked first: a launch with `HERES_UPDATE_FEED` on a file feed |
| 8 | Updates in Settings and the assistant: `setup`'s `updates`, `setUpdateCheck`, `checkForUpdates`, the Updates row and the Done step's switch; `docs/settings.md`, `docs/development.md` | 6, 7 | `swift test`; `node --test`; mock-mode review of the Updates row in each eligibility and the Done step; asked first: one launch with Check Now |
| 9 | Installing in place: `UpdateInstaller` and `SignatureVerifier`, Install and Relaunch with progress and Cancel, the relaunch after Quit's cleanup; `docs/install.md`, `docs/development.md`, README, `CLAUDE.md` | 7 | `swift test` (checksum, extraction, verification and version refusals, the swap and cleanup on temporary folders); `scripts/build.sh debug`; asked first: a debug build offers only Download…; with the Developer ID identity, one signed build updates to another end to end |
