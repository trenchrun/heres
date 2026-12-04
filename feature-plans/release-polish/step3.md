# Step 3 — The status footer

## Goal

A footer at the window's bottom takes the notice, the tracking indicator, Fetch and Pull off the toolbar. The action error banner moves above it. Only notices that report a failure stay red.

## Files affected

| File | Change |
|---|---|
| `web/index.html` | `#notice` and `#sync` move from the toolbar into a new `<footer class="statusbar">` after the panes. `#sync-error` moves between the panes and the footer |
| `web/css/app.css` | The footer's layout and look; the notice's two colours; the search field ends the toolbar at its right edge; the banner's border moves to its top |
| `web/js/main.js` | Every notice goes through one function that takes the text and whether it reports a failure |
| `web/js/sync-view.js` | Doc comment: the footer's tracking indicator with Fetch and Pull, and the banner above the footer |
| `README.md` | "The toolbar shows how far the checked-out branch is ahead …" becomes "The footer shows …", and notices are described as showing in the footer |

## Change surface

### Layout

- **Toolbar,** left to right: worktree button, agent status, branches menu, range, Follow HEAD, Uncommitted, Agents. The search field comes last, at the right edge.
- **Footer:**
  - One line, in the toolbar's background colour, with a top border and the 12 px text the panes' secondary text uses.
  - Left: the notice, taking the free width. It ellipsizes on one line, and its tooltip shows the full text.
  - Right: the tracking indicator, Fetch and Pull, hidden until the refs have loaded as today. Step 8 adds Clean Up… after Pull.
- **Error banner:** directly above the footer, with git's multi-line message and Dismiss as today.
- The notes bar and the review bar stay under the toolbar.

### Notices

```js
/** Shows `text` in the footer, red when it reports a failure; an empty text clears it. */
function showNotice(text, { failure = false } = {})

showNotice(`The pane sizes couldn't be saved: ${error.message}`, { failure: true });
```

- **Failure:** an operation failed, as in "couldn't …", "… failed" and messages carrying git's error.
- **Not a failure:** results ("Review sent to your agent.", Fetch's and Pull's notices), refusals (an action's reason, "The history hasn't loaded yet."), and "nothing to show" ("There are no uncommitted changes.", "Commit … isn't in the loaded history …").
- The code that clears a notice only while it still shows a given failure, such as `state.countsFailure`, keeps working: the text is compared as today.
- The notice keeps `role="status"`.

## Verification

- `node --test 'web/test/**/*.test.js'` passes; the view changes have no unit tests.
- Mock-mode review (`scripts/dev.sh`):
  - `?mock`: the toolbar's new order; the footer with `origin/main ↑4`, Fetch and Pull. Fetch shows its result notice, dimmed.
  - `?mock&aheadBehind=1,3`: the diverged state's disabled Pull and its tooltip.
  - `?mock&aheadBehind=0,3`: the emphasised `Pull ↓3`.
  - `?mock&actionError=fetch`: the banner above the footer, multi-line, then Dismiss.
  - `?mock&reviewError`: sending a review shows a red failure notice.
  - Narrow the window while a notice shows: the toolbar and footer don't overflow, the notice ellipsizes, and its tooltip has the full text.
  - Light and dark appearance.
