# Step 6: The setup assistant in the app

## Goal

The app opens the setup assistant at launch for a first launch, while no mode is chosen, or while git is missing. Heres ▸ Setup Assistant… opens it at any time. Settings no longer asks for the mode or shows the first-launch introduction: the assistant does.

## Files affected

| File | Change |
|---|---|
| `Sources/Heres/SetupChecks.swift` | `SetupReason` and the launch rule |
| `Sources/Heres/SetupWindowController.swift` | new: the assistant's window, hosting `setup.html` with the Settings bridge |
| `Sources/Heres/SettingsWindowController.swift` | `show()` without flags |
| `Sources/Heres/AppDelegate.swift` | the launch rule; no Open panel at launch while the assistant shows; Setup Assistant… |
| `Sources/Heres/MainMenu.swift` | Heres ▸ Setup Assistant…, after Settings… |
| `web/js/settings.js` | drops `?first` and `?chooseMode` and the mode question |
| `web/js/settings-view.js` | drops the introduction |
| `Tests/AppTests/SetupChecksTests.swift` | the launch rule |
| `docs/settings.md` | the assistant replaces the first-launch question |
| `README.md` | Install: the assistant at first launch sets up git and Claude Code |
| `CLAUDE.md` | Architecture's Heres line |

## Change surface

### The launch rule

```swift
/// Why the setup assistant opens: a first launch, a mode to choose, missing git, or the menu.
enum SetupReason: String, Sendable {
    case first, mode, git, menu
    /// The reason to open it at launch, or nil: first launch, then a missing mode, then missing git.
    static func atLaunch(firstLaunch: Bool, needsModeChoice: Bool, gitMissing: Bool) -> SetupReason?
}
```

- `firstLaunch` is today's rule: no settings file before launch.
- `gitMissing` is `GitLocator.find` throwing `developerToolsMissing`. `gitNotFound` doesn't count, since there is no installer to offer for it.

### `SetupWindowController`

```swift
/// Owns the setup assistant's window and its page.
@MainActor final class SetupWindowController: NSWindowController {
    init(bridge: SettingsBridge)
    /// Loads `setup.html?reason=<reason>` afresh and brings the window forward; only brings it forward when visible.
    func show(reason: SetupReason)
    var isVisible: Bool { get }
}
```

- The window titles itself "Welcome to Heres" for `first`, else "Set Up Heres".
- It is fixed-size: about 560 × 560, titled and closable. It isn't restored and doesn't cascade.
- It uses the same `SettingsBridge` instance as the Settings window, whose `closeSetup` closes the window the message came from.

### The app

- **At launch,** `applicationDidFinishLaunching` writes the default settings at a first launch, as today, then shows the assistant for `SetupReason.atLaunch`'s reason when there is one. Settings no longer shows at launch.
- **No Open panel** at launch while the assistant shows: `applicationShouldOpenUntitledFile` answers false. A Dock click later, with no windows open, shows the Open panel as today.
- **Heres ▸ Setup Assistant…** shows the assistant with `menu`.
- **`openFolder`** shows the Open panel, as File ▸ Open… does.

### The Settings page

`settings.js` no longer reads `?first` or `?chooseMode`, and no longer imports `createModeQuestion`. `settings-view.js` drops the introduction and its `first` input. `SettingsWindowController.show()` loads `settings.html` with no query.

### Docs

- **`docs/settings.md`:**
  - The opening says the setup assistant opens at first launch, and Heres ▸ Settings… opens the settings.
  - The first-launch question's paragraph becomes the assistant's: when it opens, its steps, how its words follow the chosen mode, and Setup Assistant….
- **README's Install** gains a sentence on the assistant.
- **`CLAUDE.md`'s Heres line:** "the Settings window" becomes "the setup assistant, shown at launch for a first launch, while no default mode is chosen or while git is missing, and from Heres ▸ Setup Assistant…; the Settings window".

## Verification

- **`swift test --filter SetupChecksTests`:** each combination of the three inputs. A first launch wins, then the mode, then git. None gives nil.
- **`node --test 'web/test/**/*.test.js'`** passes.
- **Mock-mode review of `settings.html?mock`:** no question or introduction, and the Setup section first.
- **`scripts/build.sh debug`.**
- **Asked first, one launch of the debug build:**
  - No assistant opens, since this Mac has a mode chosen and git.
  - Heres ▸ Setup Assistant… opens it at the Claude Code step in the default mode's vocabulary. Continue leads to Done, Open Folder… shows the Open panel, and Close closes the assistant.
  - Heres ▸ Settings… opens without the question.

  The first-launch and missing-git paths are covered by the launch rule's tests and step 5's mock review. A real first launch would need the user's Application Support folder moved aside.

## Left to later steps

The Done step's automatic update switch comes in step 8.
