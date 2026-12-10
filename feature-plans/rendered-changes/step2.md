# Step 2: the catalog's What changed and File views, and `setTool`

## Goal

The catalog gains What changed in the Changes region and a new switches region, File views, with Rendered Markdown, Reading view, Image compare and SVG compare. Settings lists them with their names and descriptions. Both modes' defaults stay as they are, until the steps that bring each view switch Product's defaults. The window page sets a switch on or off in its repository's mode with `setTool`, which replaces `turnOnTool`, so a file's chooser can turn its view off as well as on.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | `ToolRegion.fileViews`; the five tools; both modes' defaults unchanged |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog's order, regions and defaults |
| `Sources/GitCore/BridgeRequest.swift` | `setTool { tool, on }` in place of `turnOnTool { tool }` |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `setTool`'s decoding and refusals |
| `Sources/Heres/ModeStore.swift` | `setTool(_:on:forRepository:)` in place of `turnOn(_:forRepository:)` |
| `Sources/Heres/Bridge.swift` | Answers `setTool` |
| `Tests/AppTests/ModeStoreTests.swift` | `setTool` on and off |
| `web/js/tools.js` | The new region's and tools' names |
| `web/js/modes-model.js` | Their descriptions |
| `web/test/modes-model.test.js` | The new region's rows |
| `web/js/main.js` | The offer's Turn On sends `setTool` with `on: true` |
| `web/js/bridge.js` | Mock mode's `setTool` in place of `turnOnTool` |
| `web/test/bridge.test.js` | Mock `setTool` on and off |
| `web/test/fixtures/modes.json` | Re-recorded |
| `docs/settings.md` | The File views region and What changed, off in both modes until their views land |

## Change surface

### The catalog (`ToolCatalog.tools`), in display order

| Region | Kind | Tools |
|---|---|---|
| Words | choice | `gitTerms`, `plainWords` |
| History | choice | `laneGraph`, `timeline` |
| Details | choice | `commitPane`, `timelineCard` |
| Changes | choice | `lineDiff`, `whatChanged` |
| File views `fileViews` | switches | `renderedMarkdown`, `readingView`, `imageCompare`, `svgCompare` |
| Working state | switches | as today |
| Agent | switches | as today |
| Actions | switches | as today |

- `ToolRegion.fileViews` sits between `changes` and `workingState`, and `ToolCatalog.kind(of:)` makes it switches.
- Both modes choose `lineDiff` and have the four new switches off.
- Validation, reads, writes and both replies take the new ids through the existing code.

### Names (`TOOL_NAMES`) and descriptions (`modes-model.js`)

| Id | Name | Description |
|---|---|---|
| `whatChanged` | What changed | One scroll of every changed file, each shown by its file view, under a summary of what changed. |
| `fileViews` | File views | How each kind of file shows its changes, in the line diff's place and in What changed. |
| `renderedMarkdown` | Rendered Markdown | Markdown files as formatted documents, with their changes marked inline. |
| `readingView` | Reading view | Text files as documents to read, with their changes marked inline. |
| `imageCompare` | Image compare | Images side by side, or blended with a slider. |
| `svgCompare` | SVG compare | SVG files drawn side by side, or blended with a slider. |

### Bridge request `setTool` (an interface between components)

| Params | Reply | Refusals (field named) |
|---|---|---|
| `tool`: a switch's id; `on`: a boolean | `{}`, or `modesFailed` with the write's message | `tool` when it isn't a switch; `on` when it isn't a boolean |

- It writes the switch in the repository's mode, as `turnOnTool` wrote `true`. The store tells every window, whose pages get `modeChanged`.
- `turnOnTool` is removed.

```swift
/// Sets a switch in the repository's mode and tells the windows.
func setTool(_ tool: String, on: Bool, forRepository key: RepoKey) throws(GitError)
```

```js
await bridge.request('setTool', { tool: 'renderedMarkdown', on: false });
```

### Mock mode

`setTool` keeps a set of switches turned on and a set turned off. The `mode` reply applies them after `?off=` and `?on=`, then sends `modeChanged`. `?modesSaveError` fails it, as it failed `turnOnTool`.

## Verification

- `swift test --filter ToolCatalogTests` and `swift test --filter ModeSettingsTests`:
  - the catalog's ids and regions in the order above;
  - `fileViews` is switches, and the first four regions are still the choices;
  - both modes' defaults as above;
  - `validate` accepting `changes: whatChanged` and each new switch;
  - the Settings reply listing Changes' two options and File views' four switches.
- `swift test --filter BridgeRequestTests`:
  - `setTool` decodes a switch with `true` and with `false`;
  - it refuses a choice tool's id, an unknown id, a missing or non-boolean `on`, and an unknown key.
- `swift test --filter ModeStoreTests`: `setTool` writes `true` and `false` to the repository's current mode and runs `onChange`; a switch set back to its default leaves no key.
- `node --test web/test/modes-model.test.js web/test/bridge.test.js web/test/tools.test.js`:
  - File views' heading and four switch rows, off in both modes;
  - Changes' two options;
  - every new id has a name and a description;
  - mock `setTool` on and off, its `modeChanged`, and its failure.
- `swift run make-fixtures` changes only `modes.json`: the `modes` reply's new region and option. The two `mode` replies are unchanged.
- **Mock-mode review** of `settings.html?mock`, Engineering and Product: the File views region after Changes, its switches with their descriptions, What changed as Changes' second option, and Changed and Reset to Defaults after turning one on.
- **Mock-mode review** of `?mock&off=notes&notes`: Turn On still shows the notes.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `theToolsAreTheCatalogsInDisplayOrder` | Expects the order above | The catalog is extended |
| `ModesTests.swift` `engineeringHasEverySwitchOnButUnsavedDraftsPlainStatusGetLatestTaskCommitsAndPlainReplies` | Also expects the four new switches off | They start off |
| `ModesTests.swift` `productHasItsDefaultSwitches` | Also expects the four new switches off | Same; steps 4 and 5 turn them on |
| `BridgeRequestTests.swift` `turnOnToolDecodesASwitch`, `turnOnToolRefusesNamingItsField` | Become `setTool`'s, with `on` | `turnOnTool` is replaced |
| `ModeStoreTests.swift` `turnOnWritesToTheRepositorysCurrentMode`, `aTurnedOnToolIsActiveInTheRepositorysTools`, `eachWriteRunsOnChange` | Call `setTool(_:on: true, …)` | Same |
| `bridge.test.js` "mock turnOnTool answers {}…", "mock modesSaveError fails turnOnTool…" | Become `setTool`'s | Same |
| `modes-model.test.js` "modeRows gives Engineering a heading per region…", "modeRows gives Product its switches…" | Also expect File views' rows, off | The new region |

## Left to later steps

Each tool's effect, and Product's defaults for it: Rendered Markdown and Reading view in step 4, Image compare and SVG compare in step 5, and What changed in steps 6 and 7.
