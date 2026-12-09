# Step 7: the timeline view and Unsaved changes

## Goal

While the timeline is chosen, it takes the log pane's place:

- its cards, tracks and combined drafts;
- selection and keys;
- context menus;
- the folders' unsaved-changes cards.

Unsaved changes and Timeline card take effect only while the timeline is chosen. An uncommitted target reaches the unsaved card. Product mode now uses plain words, the timeline and Unsaved changes, with Uncommitted off.

## Files affected

| File | Change |
|---|---|
| `web/js/timeline-view.js` | New view |
| `web/js/main.js` | Picks the log or the timeline by History; lays out and feeds the timeline; selection, targets, following HEAD and menus for its cards |
| `web/index.html` | The timeline's section, in the log pane's grid area |
| `web/css/app.css` | The timeline's styles |
| `web/js/tools.js` | The timeline-only tools' rule in `isActive`; `shownControls`' lane graph controls; `targetTool` and `actionTool` for Unsaved changes |
| `web/test/tools.test.js` | The new rules; the tests named below |
| `web/js/words.js` | The view's texts |
| `Sources/GitCore/Modes.swift` | Product's defaults: Plain words, Timeline, Unsaved changes on, Uncommitted off |
| `Tests/GitCoreTests/ModesTests.swift` | Product's defaults; a file written before this step resolving to them |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/test/modes-model.test.js` | Product's switches |
| `docs/settings.md` | Product mode's tools, and the tools that need the timeline |

## Change surface

### `web/js/tools.js`

```js
/** Whether a switch is on or a choice tool is chosen; Unsaved changes and Timeline card count only while the timeline is chosen. */
export function isActive(tools, id);
/** The window's controls each shown or not, with `laneGraphControls` (branches menu, Follow HEAD, Agents, search) shown only with the lane graph. */
export function shownControls(tools);
/** The tool a navigation target needs: for an uncommitted target, Uncommitted when it's on, else Unsaved changes while the timeline is chosen, else Uncommitted. */
export function targetTool(target, tools);
/** The tools a context-menu action belongs to, any of which shows it: the `uncommitted` kind belongs to Uncommitted and Unsaved changes. */
export function actionTool(action); // → string[] | null
```

### `web/js/timeline-view.js`

```js
/** Creates the timeline: `onSelect` gets the selected card's key, `onExpand` a merge's hash and whether it expands, `onContextMenu` what was right-clicked. */
export function createTimelineView(root, { onSelect, onChoose, onExpand, onContextMenu });
// methods: showLoading(), showError(text, retry), setData(layout, { truncated, limit, emptyText }), select(key), selected(), focus(),
//          setInactive(inactive), setWords(words)
// a card's key: its hash, or `unsaved:<path>` for an unsaved card
// onContextMenu({ card, track, x, y }): a card's, or a track header's with `card` null
```

```js
timeline.setData(layoutTimeline({ ...loaded, unsaved, expanded: state.expanded, range: state.range !== null, target }, state.words), { truncated, limit });
```

**States:**

| State | Behaviour |
|---|---|
| Loading, error | As the log's, with Retry |
| Empty | "No versions yet", or "No commits yet" in git terms |
| Truncated | A banner saying only the newest versions show, with the limit |
| Version card | Who made it, with the agent icon for agents; when; the summary; tags; the names of drafts that end there; a mark on the shown folder's version |
| Combining card | Its summary, and "Show its N versions" or "Hide its versions" |
| Unsaved card | "Changes not saved as a version yet" with the count, in git terms "Uncommitted changes" |
| Pinned card | A version card above the rest, noting that it isn't on the timeline because only a tag or a remote branch reaches it |
| Track header | The track's name at its first row |
| Connectors | From each side track's last card to the card it starts from, and from an expanded combined draft's last card to the merge |
| Selected | Highlighted. Inactive while the uncommitted or range view shows without a selected card |

- Columns share the width down to a minimum, then the timeline scrolls sideways.
- Rows are virtualized like the log's: only the rows in view, and a few around them, are in the page.
- ArrowUp and ArrowDown, Page Up and Page Down, and Home and End move through the cards in row order, as the log's keys do.

### `main.js`

- **History.** With the timeline chosen, the timeline shows in the log pane and the log hides. The history loads with the All scope and the other worktrees' detached HEADs, whatever the branches menu last held, which keeps its stored choice. The lane graph's controls hide, and so does Edit ▸ Find…, whose item already belongs to the lane graph.
- **The layout's inputs:**
  - the loaded history;
  - `parseOriginHead` and `parseUserEmail` from the refs reply;
  - the unsaved counts that the changes marks use today, from `changesOf`;
  - the expanded merges, kept while the page lives;
  - the open range;
  - the current target.
- **Selecting:**
  - a version or pinned card shows its changes, as selecting a commit in the log does;
  - the shown folder's unsaved card shows the uncommitted view;
  - another folder's unsaved card shows that folder with its changes, as the worktree menu's Show Uncommitted Changes does.
- **The uncommitted view** selects the shown folder's unsaved card while Unsaved changes is active, and leaves the timeline inactive otherwise.
- **Following HEAD.** When the shown folder's HEAD moves and its previous HEAD's card was selected, the new HEAD's card is selected.
- **Targets.**
  - A commit target selects its card.
  - A commit that's loaded but on no track becomes the pinned card, and one inside a combined draft expands it.
  - A commit that isn't loaded keeps today's notice.
  - An uncommitted target needs `targetTool`'s tool, or offers it.
- **Context menus:**
  - a version or pinned card: the commit menu;
  - a worktree draft's header or another folder's unsaved card: its worktree menu;
  - a branch draft's header: its ref menu.

  All are filtered by `activeItems`, as today.
- Turning History, Unsaved changes or Uncommitted on or off applies at once, as the other tools do.

### Product's defaults (`ToolCatalog.defaults(.product)`)

- Words: `plainWords`.
- History: `timeline`.
- `unsaved` on, `uncommitted` off.
- The other defaults are unchanged.

## Verification

- `node --test web/test/tools.test.js`:
  - `isActive` for Unsaved changes and Timeline card with each history;
  - the lane graph's controls with each history;
  - `targetTool` for an uncommitted target with each combination of Uncommitted, Unsaved changes and history;
  - `actionTool` for the `uncommitted` kind;
  - Product's controls and menus from the re-recorded fixture.
- `swift test --filter ToolCatalogTests` and `--filter ModeSettingsTests`:
  - Product's defaults;
  - a modes file written before this step, with `tools.product` holding `ranges: true` and `pull: false`, resolving to the new defaults with Ranges on.
- `swift run make-fixtures` changes only the Product `mode` reply and the `modes` reply's Product values in `modes.json`.
- `scripts/build.sh debug`.
- **Mock-mode review:**
  - `?mock=website&mode=product`: the layout step 6 states, three unsaved cards, both combining cards expanded and collapsed, keys, selecting each kind of card, and the commit, worktree and ref menus;
  - `&navigate=<hash of "Redesign the footer">`: a target expanding a combined draft;
  - `&navigate=<hash of "Fix a typo on the plans page">`: a pinned target;
  - `&navigate=uncommitted`: the unsaved card selected;
  - `?mock=website&mode=product&off=unsaved&navigate=uncommitted`: the offer of Unsaved changes;
  - `?mock=website&on=timeline`, Engineering mode: the timeline with the Uncommitted toggle, and a range from `&navigate=<16>&base=<11>`;
  - `?mock&on=timeline`: the scripted fixture's merges, octopus merge and worktrees;
  - `?mock`: the lane graph unchanged.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `productHasItsDefaultSwitches` | Expects Uncommitted off and Unsaved changes on | Product's defaults change |
| `ModesTests.swift` `eachModeChoosesEachRegionsFirstTool` (step 1's name) | Becomes Engineering choosing each region's first tool, and Product choosing Plain words and Timeline | Same |
| `ModesTests.swift` `aChosenToolAndAnOnSwitchAreActive` | Product's laneGraph check becomes timeline | Same |
| `tools.test.js` "parseModeReply reads the fixture's Product reply…" | Becomes "parseModeReply reads the fixture's Product reply", expecting the new choices and switches | Same; later steps change Product's tools |
| `tools.test.js` "Product's defaults hide…" | Becomes "Product's defaults hide the controls of the tools it has off", adding the lane graph controls and the Uncommitted toggle | Same |
| `tools.test.js` "actionTool gives each menu action kind its tool…" | Expects tool lists, the `uncommitted` kind's with both tools | `actionTool` returns the tools any of which shows an item |
| `modes-model.test.js` "modeRows gives Product its switches…" | Uncommitted off, Unsaved changes on | Same |

## Left to later steps

- The card's details: step 8.
- The status sentences on track headers: step 9. Track headers that open folders: step 10.
- Search and the Agents filter in the timeline are out of scope.
