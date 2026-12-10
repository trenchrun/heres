# Step 1: Task commits and Plain replies in the catalog, with their costs in Settings

## Goal

The catalog gains Task commits and Plain replies: switches in the Agent region, after Reviews, off in Engineering and on in Product. GitCore resolves a repository's tools in one call. Settings lists the two with their names, descriptions and cost lines, and takes the costs from caps that the `modes` reply now carries.

The tools have no effect yet: step 2 delivers their review instructions, and step 3 their session instruction. Neither shows anything in the window, so turning them on in Product changes nothing a user sees until then.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | The two tools; Product's defaults; `tools(ofRepository:)`; the Settings reply's `costs` |
| `Sources/GitCore/AgentSettings.swift` | `AgentCosts.sessionInstruction` and `AgentCosts.reviewSentence` |
| `Tests/GitCoreTests/ModesTests.swift` | The tests named below |
| `web/js/tools.js` | The two names |
| `web/js/modes-model.js` | The two descriptions; the `costs` check; each row's `cost` |
| `web/js/modes-view.js` | A row's cost line |
| `web/test/modes-model.test.js` | The tests named below |
| `web/test/tools.test.js` | Product's reply; the two switches hide no control |
| `web/test/fixtures/modes.json` | Re-recorded |

## Change surface

### The catalog

- The Agent region's tools, in order: `status`, `plainStatus`, `notes`, `selection`, `reviews`, `taskCommits`, `plainReplies`.
- Engineering's defaults have both off. Product's have both on.
- Validation, reads, writes and the window's `mode` reply take the new ids through the existing code.

### `ModeSettings`

```swift
/// The tools of the repository's mode, as `mode(ofRepository:)` picks it.
public func tools(ofRepository commonDir: String) -> ResolvedTools

let on = modes.tools(ofRepository: commonDir).on
```

### `AgentCosts`

| Constant | Value | Doc |
|---|---|---|
| `sessionInstruction` | 600 | The most characters of Task commits' session instruction. |
| `reviewSentence` | 100 | The most characters of each review sentence of Task commits and Plain replies. |

### The Settings `modes` reply

The reply gains `costs`. Its other fields are unchanged:

```json
{"defaultMode": null, "modes": [...], "costs": {"charactersPerToken": 4, "sessionInstruction": 600, "reviewSentence": 100}}
```

### Names, descriptions and cost lines

| Id | Name | Description | Cost line |
|---|---|---|---|
| `taskCommits` | Task commits | Asks agents to commit after each task, with a summary in plain words of what changed for your project's users, to push only when you ask, and to name new branches and worktrees plainly. | Costs up to about *S* tokens at the start of each agent session in a repository in this mode, and *R* with each review. Applies to new sessions. |
| `plainReplies` | Plain replies | Asks agents to reply to review comments in plain words, without code, file names or git terms. | Costs up to about *R* tokens with each review an agent reads. |

- *S* is `sessionInstruction`, and *R* is `reviewSentence`, each divided by `charactersPerToken` and rounded up. With today's caps they're 150 and 25.
- `parseModesReply` checks that `costs` is an object and that each of its three values is a positive whole number. Otherwise it throws `expected costs.<key> to be a positive whole number, got <value>`, or `expected costs to be an object` when `costs` is missing or not an object.
- `modeRows` gives every row a `cost`: the line above for the two tools, null for every other row.

### The row view (`modes-view.js`)

- **Inputs:** a row's `cost`.
- **States:**
  - With a cost, the row shows it below its description, as the agent settings' rows show theirs (`setting-cost`).
  - With a null cost, the row shows no cost line.

## Verification

- **`swift test --filter ToolCatalogTests` and `swift test --filter ModeSettingsTests`:**
  - the catalog's order above;
  - each mode's defaults;
  - `validate` accepting `taskCommits` and `plainReplies` with true or false;
  - `tools(ofRepository:)`. For a file whose default mode is Product, with `/a/.git` in Engineering and Product's `plainReplies` stored off: `/a/.git` gets Engineering's defaults, and `/b/.git` gets Product's defaults without `plainReplies`;
  - the Settings reply's `costs` holding the three caps.
- **`node --test web/test/modes-model.test.js web/test/tools.test.js`:**
  - the two rows' names, descriptions and cost lines from the recorded reply;
  - a cost line rounding up: a `sessionInstruction` of 602 reads "about 151 tokens";
  - no cost line on any other row;
  - the refusals of a reply without `costs`, and of a `reviewSentence` of 0;
  - Product's `mode` reply with both on.
- **`swift run make-fixtures`** changes only `web/test/fixtures/modes.json`: the `modes` reply's `costs` and two new rows per mode, and Product's `mode` reply's `on` gaining both.
- **Mock-mode review** of `settings.html?mock`, on the re-recorded `modes.json`:
  - Engineering: Task commits and Plain replies off, each with its description and cost line;
  - Product: both on;
  - turning one off in Product marks it Changed and enables Reset to Defaults;
  - no other row shows a cost line.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `theToolsAreTheCatalogsInDisplayOrder` | Expects the Agent region's order above | The catalog is extended |
| `ModesTests.swift` `engineeringHasEverySwitchOnButUnsavedDraftsPlainStatusAndGetLatest` | Becomes `engineeringHasEverySwitchOnButUnsavedDraftsPlainStatusGetLatestTaskCommitsAndPlainReplies` | Engineering has the new switches off |
| `ModesTests.swift` `productHasItsDefaultSwitches` | Its expectation (the file's `productOff`) keeps the two on | Product has them on |
| `ModesTests.swift` `validateAcceptsTheNewSwitches` | Adds `taskCommits` and `plainReplies` | Same |
| `ModesTests.swift` `theSettingsReplyListsEachModesRegionsAndTools` | The Agent region's two new tools, and `costs` | The reply is extended |
| `modes-model.test.js` "modeRows gives Engineering a heading per region…" | Adds the two rows, off | The catalog is extended |
| `modes-model.test.js` "modeRows describes the new switches" | Adds Task commits and Plain replies | Same |
| `tools.test.js` "parseModeReply reads the fixture's Product reply" | `on` gains both | Product has them on |
| `tools.test.js` "`<tool>` off hides exactly…" | `everySwitch` gains both, and the table gains both, hiding no control | Neither shows anything in the window |
