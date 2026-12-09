# Step 4: tools offer themselves

## Goal

When something arrives that needs a tool that's off in the window's mode, the window offers to turn that tool on instead of dropping it. Turn On sticks in the mode and shows what arrived. Dismiss drops it.

## Files affected

| File | Change |
|---|---|
| `web/js/tools.js` | `targetTool`, `keyTool` and `offerText` |
| `web/js/offer-view.js` | New: the offer bar |
| `web/index.html` | `<div id="offer" hidden>` after the review bar |
| `web/js/main.js` | Offers for navigations, notes, review replies and the two keys; Turn On and Dismiss |
| `web/js/bridge.js` | Mock mode's `turnOnTool` |
| `web/css/app.css` | The offer bar, styled like the notes and review bars |
| `web/test/tools.test.js` | The new functions |
| `web/test/bridge.test.js` | The mock `turnOnTool` |

## Change surface

### `web/js/tools.js`

```js
/** The switch a navigation target needs: notes, ranges for a target with a base, uncommitted for one without; null when every mode has it. */
export function targetTool(target) // → string|null
/** The switch ⌘↩ or ⇧⌘↩ needs: { shift: false } → 'selection', { shift: true } → 'reviews'. */
export function keyTool({ shift }) // → string
/** The offer's text and button title for what arrived, the tool it needs and the window's mode. */
export function offerText({ arrived, tool, mode }) // → { text, turnOn }

const { text, turnOn } = offerText({ arrived: 'notes', tool: 'notes', mode: 'product' });
```

`arrived` is one of these. `text` reads "<what arrived>, but <tool name> is off in <mode name> mode.", and `turnOn` reads "Turn On <tool name>".

| `arrived` | What arrived | Source |
|---|---|---|
| `notes` | Notes from your agent | a note set from `takeNavigation` |
| `range` | A range of commits | a target with a base, from `heres diff`, a link, or a Review Work run elsewhere |
| `uncommitted` | The uncommitted changes | an uncommitted target without a base |
| `replies` | Replies from your agent | `takeReplies` |
| `selection` | ⌘↩ to send a selection | the key |
| `review` | ⇧⌘↩ to send a review | the key |

### The offer bar

```js
/** Creates the offer bar in `root`; `onTurnOn` and `onDismiss` run from its buttons. */
export function createOfferBar(root, { onTurnOn, onDismiss }) // → { show(state) }
```

| State | Shows |
|---|---|
| `{ kind: 'hidden' }` | nothing |
| `{ kind: 'offering', text, turnOn }` | the text, the Turn On button titled `turnOn`, and Dismiss |
| `{ kind: 'busy', text, turnOn }` | the same with both buttons disabled |
| `{ kind: 'failed', text, turnOn, message }` | the same, enabled, with the failure below as an alert |

### The page

- **Holding what arrived.** It holds one pending item at a time: a target, a note set or replies. A newer arrival replaces the offer and its pending item, as a newer navigation replaces the current one today.
- **Turn On** sends `turnOnTool { tool }` and shows busy.
  - On success, it waits for the `modeChanged` that follows, then hides the bar and applies the pending item as today: it navigates, shows the notes or the replies.
  - For a key, it doesn't send anything, so the user presses again with the tool on.
  - On failure, it shows `failed` with the bridge's message.
- **Dismiss** hides the bar and drops the pending item.
- **The keys.** The page's keydown handlers check `keyTool` before sending. With the tool off, they show the offer instead of sending. A focused comment editor keeps ⌘↩ as today.
- **A `modeChanged` that turns the tool on another way,** from Settings or View ▸ Mode, also applies the pending item and hides the bar.

### Mock mode

`turnOnTool` adds the tool to the current mock mode's `on`, answers `{}` and sends `modeChanged`. `?modesSaveError` makes it fail with `modesFailed`, using the same message as step 5's failed write.

## Verification

- `node --test web/test/tools.test.js`:
  - `targetTool` for a commit, a commit with a file and lines, a target with a base, an uncommitted target with and without a base, and a note set.
  - `keyTool` for both keys.
  - `offerText` for each `arrived`, in both modes' names.
- `node --test web/test/bridge.test.js`: the mock `turnOnTool` and its failure.
- `node --test 'web/test/**/*.test.js'`.
- **Mock-mode review:**
  - `?mock&off=notes&notes`: the offer for notes. Turn On shows the notes, and the notes bar keeps showing while the page stays open.
  - `?mock&mode=product&navigate=<hash>&base=<hash>`: the offer for a range. Dismiss leaves the log as it was, and Turn On opens the range.
  - `?mock&mode=product`: ⌘↩ shows the offer for Send Selection, and after Turn On the next ⌘↩ sends.
  - `?mock&off=notes&notes&modesSaveError`: Turn On fails and shows the message.
  - `?mock&notes` and `?mock&navigate=<hash>&base=<hash>` (Engineering): no offer.
