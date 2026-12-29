# Step 8: Updates in Settings and the assistant

## Goal

Settings' Setup section gains an Updates row: the running version, the switch for automatic checks, and Check Now. The assistant's Done step shows the same switch, so the update check is visible from the first launch.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/SettingsRequest.swift` | `setUpdateCheck` and `checkForUpdates` |
| `Sources/Heres/SettingsBridge.swift` | `setup`'s `updates`, and the two kinds |
| `Sources/Heres/AppDelegate.swift` | gives the bridge the checker and the manual check |
| `web/js/setup-model.js` | parses `updates`; the Updates row; the Done step's switch |
| `web/js/setup-view.js` | a switch in a row |
| `web/js/setup-assistant-view.js` | the switch on the Done step |
| `web/js/words.js` | the texts in both vocabularies |
| `web/js/bridge.js` | the mock's updates |
| `Tests/GitCoreTests/SettingsRequestTests.swift` | the two kinds |
| `Tests/AppTests/SettingsBridgeTests.swift` | `updates` and the two kinds |
| `web/test/setup-model.test.js` | the row and the switch |
| `web/test/bridge.test.js` | the mock |
| `docs/settings.md` | the Updates row, and the switch in the assistant |
| `docs/development.md` | the mock parameter |

## Change surface

### Requests (interface)

| Kind | Params | Reply data |
|---|---|---|
| `setup` | none | step 3's data plus `updates: { automatic: boolean, version: string, eligibility: 'canInstall'\|'homebrew'\|'unsigned'\|'translocated'\|'readOnly'\|'notWritable' }` |
| `setUpdateCheck` | `{ on: boolean }` | the `setup` data, after writing `checksForUpdates` |
| `checkForUpdates` | none | `{}`, after the manual check's window opens |

- `automatic` is the stored switch, absent meaning on.
- `version` is the running app's `CFBundleShortVersionString`.
- `eligibility` flattens `Eligibility`, the location cases taking `AppLocation`'s names.
- Turning the switch on starts no check at once. The next hourly tick checks when one is due.

### The Updates row (view)

| Eligibility | Shows |
|---|---|
| `canInstall` | "Heres <version>", the switch "Check for updates automatically", what it contacts (GitHub, once a day), and Check Now |
| `homebrew` | the version, "Homebrew updates Heres: brew upgrade heres" with Copy, and Check Now |
| `unsigned` | the version, "This build isn't signed with a Developer ID, so it doesn't update itself", and Check Now |
| `translocated`, `readOnly` | the version, "Heres updates itself once it's in Applications", and Check Now |
| `notWritable` | the version, "Heres can't update itself: you can't change the folder it's in", and Check Now |

- The switch disables while its write is in flight. A failed write shows under the row.
- **The Done step** shows the switch and its line only for `canInstall`.
- **Vocabulary:** git terms name GitHub Releases; plain words say "asks GitHub whether a new version is out".

### The mock bridge

| Parameter | Effect |
|---|---|
| `?updates=homebrew\|unsigned\|translocated\|readOnly\|notWritable` | the eligibility; `canInstall` without it |
| `?updateCheckError` | `setUpdateCheck` fails as `settingsFailed` |

`setUpdateCheck` stores the value for the page's life. `checkForUpdates` records its kind in `globalThis.heres.lastAction`. The version is a fixed `1.0.0`.

## Verification

- **`swift test --filter SettingsRequestTests`:** `setUpdateCheck` needs a boolean `on`. Both kinds refuse other params.
- **`swift test --filter SettingsBridgeTests`:** `updates` from an injected eligibility and a `UserDefaults` suite. `setUpdateCheck` writes the key and answers with it. `checkForUpdates` calls the injected manual check.
- **`node --test web/test/setup-model.test.js`:** the row in each eligibility and both vocabularies. The Done step's switch only for `canInstall`. A reply without `updates` is refused, naming it.
- **`node --test web/test/bridge.test.js`:** each parameter, and the stored switch.
- **`node --test 'web/test/**/*.test.js'`** and `swift test` pass.
- **Mock-mode review:**
  - `settings.html?mock` in each `&updates=`, with the switch toggled and `&updateCheckError`;
  - `setup.html?mock`'s Done step, with and without `&updates=homebrew`.
- **Asked first, one launch:** Settings shows the Updates row as `unsigned`. Check Now opens the update window, with step 7's file feed in `HERES_UPDATE_FEED`.
