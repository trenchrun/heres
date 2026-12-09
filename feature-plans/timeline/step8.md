# Step 8: Timeline card

## Goal

While Timeline card is active, which needs the timeline, the selected card expands to hold the version's details, and the details pane leaves the layout. The unsaved card holds what its changes are compared with, and a range's header holds the range's summary. Notes, comments and the comment editor keep working there. Product mode now uses Timeline card.

## Files affected

| File | Change |
|---|---|
| `web/js/timeline.js` | `cardDetails` |
| `web/test/timeline.test.js` | `cardDetails` |
| `web/js/details-view.js` | A card layout beside the pane layout; `setLayout` |
| `web/js/timeline-view.js` | The selected card, or a range's header, hosts an element; that card stays rendered and measured |
| `web/js/panes.js` | A layout without the details pane |
| `web/js/main.js` | Moves the details view between the pane and the selected card as Timeline card turns |
| `web/css/app.css` | The expanded card's styles |
| `web/js/words.js` | The card's texts |
| `Sources/GitCore/Modes.swift` | Product's Details default: `timelineCard` |
| `Tests/GitCoreTests/ModesTests.swift` | Product's choices |
| `web/test/fixtures/modes.json` | Re-recorded |
| `web/test/tools.test.js` | Product's reply |
| `docs/settings.md` | Product mode's tools |

## Change surface

### `web/js/timeline.js`

```js
/** The rows of a selected version's card: who made it, with each agent's matched identity; when, in full; its description after the summary;
    the drafts and tags naming it. */
export function cardDetails({ commit, agents, labels, userEmail }, words);
// → { who: string, identities: string[], when: string, description: string, names: string[], tags: string[] }
```

- `commit` is `parseCommit`'s.
- The card has no hash, parents or committer. Copy Link and, in git terms, Copy Hash stay in the card's menu.

### `web/js/details-view.js`

```js
/** Lays the details out for the commit pane or for a timeline card; a change redraws what shows. */
setLayout(layout); // 'pane' | 'card'
```

- In the card layout, a commit shows `cardDetails`' rows, then its notes and comments.
- The uncommitted summary shows what the changes are compared with, and their counts, without the heading the pane shows.
- The range summary shows its ends and counts.
- Loading and error messages show inside the card.

### `web/js/timeline-view.js`

```js
/** Puts `element` in the selected card below its own lines, or in the range track's header; null takes it out. */
host(element);
```

- The hosting card stays in the page while it's scrolled out of view, so an open comment editor keeps its text and focus.
- Its height is measured, and the rows below it move with it.
- Revealing a note or a comment there scrolls the card into view first.

### `web/js/panes.js`

```js
/** Shows the details pane in the grid, or lays out the files pane in its place. */
setDetails(shown);
```

- The stored splits keep their values.
- Without the details pane, the right-hand column holds the files pane above the diff split.

### `main.js`

- With Timeline card active, the details view's root goes into the timeline's selected card in its card layout, and `panes.setDetails(false)`:
  - a version or pinned card holds the commit's details;
  - the shown folder's unsaved card holds the uncommitted summary;
  - a range's header holds its summary.
- Otherwise the root goes back to the details pane in its pane layout.
- A change of Details or History moves it at once.

## Verification

- `node --test web/test/timeline.test.js`: `cardDetails` for a commit by you, by an agent with its identity, with a description and without, with drafts and tags naming it, in both vocabularies.
- `swift test --filter ToolCatalogTests`: Product's choices with Timeline card.
- `swift run make-fixtures` changes only `modes.json`'s Product values.
- `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review**, `?mock=website&mode=product`:
  - a selected card of Claude's with its identity;
  - the merge card of "new footer";
  - the unsaved card;
  - `?mock&mode=product&notes`, on the scripted set: notes on a version show in its card, and the next note moves to its own card;
  - a comment draft on a version, kept while scrolled out of view and back;
  - a pinned target;
  - a range in `?mock=website&on=timeline,timelineCard&navigate=<16>&base=<11>`;
  - `?mock=website&on=timeline`: the commit pane beside the timeline;
  - `?mock`: the panes unchanged.

## Tests changed

| Test | Change | Reason |
|---|---|---|
| `ModesTests.swift` `eachModeChoosesEachRegionsFirstTool` | Product also chooses Timeline card | Product's defaults change |
| `tools.test.js` "parseModeReply reads the fixture's Product reply" | Product's choices include `details: timelineCard` | Same |
