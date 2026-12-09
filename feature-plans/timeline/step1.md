# Step 1: the catalog's seven new tools

## Goal

The catalog gains Plain words, Timeline, Timeline card, Unsaved changes, Drafts, Plain status and Get latest. Settings lists them with their names and descriptions. Both modes' defaults stay as they are: the new switches are off and the new choices unchosen. Each tool takes effect in a later step, which also makes it one of Product's defaults. Mock mode gains `?on=` to review a tool before it's a default.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Modes.swift` | The seven tools in the catalog; both modes' defaults unchanged |
| `Tests/GitCoreTests/ModesTests.swift` | The catalog's new order and defaults; the tests named below |
| `web/js/tools.js` | The seven tools' names |
| `web/js/modes-model.js` | The seven tools' descriptions |
| `web/test/modes-model.test.js` | Product's switches and the choice rows' options, as named below |
| `web/js/bridge.js` | Mock mode's `?on=` |
| `web/test/bridge.test.js` | `?on=` and its refusals |
| `web/test/fixtures/modes.json` | Re-recorded |

## Change surface

### The catalog (`ToolCatalog.tools`), in display order

| Region | Tools |
|---|---|
| Words | `gitTerms`, `plainWords` |
| History | `laneGraph`, `timeline` |
| Details | `commitPane`, `timelineCard` |
| Changes | `lineDiff` |
| Working state | `uncommitted`, `unsaved`, `worktrees`, `drafts`, `ranges` |
| Agent | `status`, `plainStatus`, `notes`, `selection`, `reviews` |
| Actions | `fetch`, `pull`, `getLatest`, `switch`, `newBranch`, `cleanUp` |

- `ToolCatalog.defaults(_:)` keeps each choice region's first tool for both modes.
  - Engineering has every switch on except `unsaved`, `drafts`, `plainStatus` and `getLatest`.
  - Product also has `ranges`, `selection`, `switch`, `newBranch` and `cleanUp` off.
- Validation, reads, writes and both replies take the new ids through the existing code. Neither reply changes shape.

### Names (`TOOL_NAMES`) and descriptions (`modes-model.js`)

| Id | Name | Description |
|---|---|---|
| `plainWords` | Plain words | Plain words: version, draft, combined, what changed, folder, and changes not saved as a version yet. |
| `timeline` | Timeline | One card per version, with who made it, when and its summary, and drafts not yet combined as side tracks. |
| `timelineCard` | Timeline card | The selected version's details in its timeline card. With the lane graph, the commit pane shows. |
| `unsaved` | Unsaved changes | The changes not saved as a version yet, as the first card of each folder's track in the timeline. With the lane graph, use Uncommitted. |
| `drafts` | Drafts | The drafts switcher in the toolbar, for the folder and each draft's folder, where agents work. |
| `plainStatus` | Plain status | Your agent's status as a sentence in the toolbar, such as “Claude is working on Website”. |
| `getLatest` | Get latest | The Get latest button and Repository ▸ Get Latest: Fetch, then Pull. |

### Mock mode's `?on=<tool>[,<tool>…]`

- **For a switch:** it adds the id to the mocked `mode` reply's `on`.
- **For a choice tool:** it sets the tool's region in `choices`. The region comes from the modes fixture's recorded `modes` reply, whose regions list their options.
- `?on=` applies after `?off=`.
- An id that's neither fails the `mode` request with `invalidRequest`: `Invalid on: "<id>" isn't a tool.`

```text
?mock&on=timeline,timelineCard,unsaved
```

## Verification

- `swift test --filter ToolCatalogTests` and `swift test --filter ModeSettingsTests`:
  - the catalog's ids and regions in the order above;
  - ids unique across regions and tools;
  - each mode's defaults as above;
  - `validate` accepting `history: timeline`, `details: timelineCard` and `words: plainWords`;
  - a stored `history: timeline` resolving to the timeline;
  - the Settings reply listing each choice region's two options and the new switches.
- `node --test web/test/modes-model.test.js web/test/bridge.test.js web/test/tools.test.js`:
  - Product's off switches;
  - a choice row's two options;
  - `?on=` for a switch and for a choice tool;
  - `?on=` after `?off=`;
  - the refusal of an unknown id.
- `swift run make-fixtures` changes only `modes.json`: the `modes` reply's new rows and options. The two `mode` replies are unchanged.
- **Mock-mode review** of `settings.html?mock`, Engineering and Product: each region's tools with their names and descriptions, the choice regions' second option, and Changed and Reset to Defaults after choosing one.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `theToolsAreTheCatalogsInDisplayOrder` | Expects the order above | The catalog is extended |
| `ModesTests.swift` `engineeringHasEverySwitchOn` | Becomes Engineering having every switch on but the four new ones | The new switches start off |
| `ModesTests.swift` `productHasRangesSendSelectionSwitchNewBranchAndCleanUpOff` | Becomes `productHasItsDefaultSwitches`, also expecting the four new switches off | Same; later steps change which switches Product has |
| `ModesTests.swift` `eachModeChoosesTheOneToolOfEachChoiceRegion` | Becomes `eachModeChoosesEachRegionsFirstTool` | Choice regions now have two tools |
| `ModesTests.swift` `unknownKeysAndAnUnknownChoiceAreIgnored`, `aWriteKeepsUnknownKeysAndAnUnknownChoice` | Their unknown choice becomes `history: filmstrip`, and their unknown key `pictures: true` | `timeline` and `plainWords` are now known |
| `modes-model.test.js` "modeRows gives Product its switches…" | Also expects Unsaved changes, Drafts, Plain status and Get latest off | The new switches start off |
| `modes-model.test.js` "modeRows names a choice row's region and options" | Expects Git terms and Plain words | Words has two tools |

## Left to later steps

Each tool's effect, and Product's defaults for it: Plain words in steps 2 to 4 (Product's default in step 7), the timeline and Unsaved changes in step 7, Timeline card in step 8, Plain status in step 9, Drafts in step 10, and Get latest in steps 11 and 12.
