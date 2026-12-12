# Step 7 — The Website view's comments

## Goal

In the Website view, the user can:

- pin an element, select text, or comment on the page;
- write the comment in a margin beside the sides, with screenshots while Screenshots is on;
- see each side's comments as cards in the margin and numbered pins on the page;
- step to a page comment, which opens the view at its page.

Page comments also show in the HTML file's diff or section when the view is closed. The mock preview simulates pins and selections, so the flow can be reviewed in mock mode.

## Files affected

| File | Change |
|---|---|
| `web/js/site-view.js` | Pin and Comment in the chrome; the margin beside the sides, by side; pin mode's hint |
| `web/js/main.js` | Each side's file and latest selection; `previewMark` events; making page comments; `previewPins`; stepping to page comments |
| `web/js/site-comments.js` | `commentMark`, the mark Comment uses |
| `web/js/review-view.js` | A margin card shows its pin's number and its side's label in side by side |
| `web/js/words.js` | The view's new texts, in both vocabularies |
| `web/css/app.css` | The margin, Pin's pressed state, the hint |
| `web/js/bridge.js` | The mock preview: `file` on `loaded`, pin mode, `?previewSelection`, `previewPins` replies, `?pinsMissing` |
| `web/test/site-comments.test.js` | Choosing the mark for Comment |
| `README.md` | Comments on website pages in Product mode |
| `docs/development.md` | The mock preview's new parameters |
| `docs/claude-code.md` | A screenshot's read may ask for permission in the default permission mode |
| `CLAUDE.md` | Architecture's Heres line: the preview reports selections and pins, and the app writes screenshots |

## Change surface

### The Website view

`createSiteView` gains callbacks `onPin()` and `onComment()`. `show(view)`, in the `shown` state, gains:

| Input | Meaning |
|---|---|
| `comments` | `null`, or `{ before: Node[], after: Node[] }`: each side's cards and editor, in margin order |
| `pinMode` | Whether Pin is pressed |
| `canComment` | Whether Pin and Comment show: Reviews is on |

**States:**

- **No margin.** `comments` is null: the sides take the whole width, as now.
- **Margin.**
  - The sides take the width less 280 px, and the margin lists each shown side's nodes under its label: "Before" and "After" in side by side, no label in One at a time.
  - A side with no nodes shows nothing.
  - The boxes' new rectangles reach the app through the existing frames report.
- **Pin mode.** Pin is pressed, and a hint under the chrome reads `words.site.pinHint`: "Click something on the page to pin it. Esc cancels."
- **Not shown.** Pin and Comment are hidden while `canComment` is off, and in states other than `shown`.

### The page (`main.js`)

- **Each side's file.**
  - `preview` events' `file` is kept per side with the address.
  - A side's latest selection from `previewMark` `selection` events is kept until the side loads another page, or the selection empties.
- **Pin.** It sends `previewPinMode {on}` with the opposite of the current state. `pinModeEnded` and `pin` events turn it off in the page.
- **Comment and ⇧⌘K.** While the Website view shows, both comment through `siteComment(mark, previewSide)`. The mark is the most recently reported side's selection. With none, the comment is on the page of the shown side: After, or the side shown in One at a time.
- **Making a page comment:**
  1. `addRefusal` is checked.
  2. **The source.** The side's file is read with `content` at the side's version: a commit's hash, or none for the working tree. A failure or a file over the limit gives `source` null and shows `words.site.linesUnread`.
  3. **The fields.** `pageCommentFields` gives them, joined to `shownPlace`'s place fields. A refusal shows as a notice.
  4. **The screenshot.** While Screenshots is on, the page asks for `screenshot {view: side, rect}`. `rect` is the mark's rectangle, or the whole viewport for a page comment, which the app clamps. A failure shows `words.review.screenshotFailed` and goes on without one.
  5. **The editor** opens in the side's margin. For a pin, the pending pin stays drawn through `previewPins`.
- **Pins.** `previewPins` is sent for each side with `pinsParams(side, commentsOnSide(…), { current, editor })` whenever any of these changes:
  - the review, the current comment or the editor;
  - the side's file, or the place shown.

  `reveal` names the current comment's key after stepping to it.
- **`pins` events** set each side's `{found, top}` by key. The margin redraws in `marginOrder`.
- **`pinClicked`** makes the comment current, as a card's click does.
- **Stepping to a page comment.** `showComment` keeps the Website view instead of closing it:
  1. It shows the comment's place.
  2. It opens the view at the comment's `page`, in One at a time on its side when that side is Before.
  3. It sends `reveal`.
- **Comments elsewhere.** A page comment on a file the shown changes list sits at the top of its diff or section, labelled with its page, as step 3 placed it. When the file isn't listed, it's in the details pane.
- **Cancelling, deleting and closing** discard screenshots as step 4 does.

```js
/** The mark Comment uses: the most recently reported selection, else none for a comment on the shown side's page. */
export function commentMark(selections, shownSide) // site-comments.js → { previewSide, mark: { quote, element, rect } | null }
```

### Cards in the margin

`commentCard` shows the pin's number as its title, as now ("Comment 3", "Draft"), and the side's label in side by side. The quote and the badges are as in step 4: a comment not found is Changed since, or Outdated in git words.

### Mock preview

- **`loaded` events** carry `file`: `addressPath(address, root)`, with the root read from the frame's host, as the scheme resolves an index page.
- **`previewPinMode {on: true}`** posts, one tick later, a `previewMark` `pin` on the After side:
  - the page's first `h1`: `{tag: "h1", index: 0, id: null, classes: null, path: "body > h1:nth-of-type(1)", html: "<h1>…"}`;
  - its quote;
  - a rectangle of 600 × 60 CSS px.
- **`?previewSelection=<side>:<text>`** posts a `selection` event with that quote and the same element, once the side loads.
- **`previewPins`** replies, one tick later, with a `pins` event:
  - every pin found, with tops 100 px apart in order;
  - every pin not found with `?pinsMissing`.

## Verification

- `node --test`: `site-comments.test.js` checks `commentMark` with no selection, one side's, and the more recent of two.
- **Mock-mode review of `?mock=website&mode=product`, opening the Website view on Change the hero text:**
  - Pin pins the heading. The editor opens in After's margin, and the card names `index.html` with the heading's lines.
  - `globalThis.heres.screenshots.taken` gains a path.
  - Sent, `globalThis.heres.lastReviewSent` carries `page`, `file`, `side`, `quote`, `element` and `lines`.
  - `&previewSelection=after:Care for every paw`: Comment makes a comment with that quote.
  - Comment with no selection makes a comment on the page.
  - `&previewSelection=before:…`: the comment is on Before, with `side` old.
  - `&pinsMissing`: cards show Changed since, last in the margin.
  - Stepping with the review bar opens the Website view at the comment's page. With the view closed, the comment shows at the top of `index.html`'s section, labelled with its page.
  - In Engineering mode, `?mock=website&on=sitePreview` shows the same with Outdated for not found.
  - With Reviews turned off in Settings, Pin and Comment are hidden.
- `scripts/build.sh debug`.
- **Launch, asked first:** the debug build in Product mode, on a scratch repository in the scratchpad:
  - **The site:** `index.html` with a heading, two sections with the same class, a button whose click handler changes the heading, and a script that adds a paragraph on load; `about.html`.
  - **Its commits:**
    1. the site;
    2. a change to a section's text.
  - **Checks:**
    - Pin outlines elements under the pointer. Clicking the button pins it without running its handler.
    - Esc leaves pin mode.
    - A pinned section's card names `index.html` and its lines. The script-added paragraph pinned names no lines.
    - Text selected on Before makes a comment on `old`.
    - A PNG is written in `screenshots/`, showing the pin.
    - After Send Review, `heres review` in the repository prints the comments with `page`, `file`, `lines`, `element` and `screenshot`.
    - `heres review reply` shows replies on the margin's cards.
    - **Changed since.**
      1. An edit to the other section's text in the working tree, with the uncommitted changes shown.
      2. A pin on the first section.
      3. Then an edit to that section's text: After reloads, and its card shows Changed since.
    - The pins stay on their elements when the side scrolls and when the window resizes.

## Left for later

- Comments from older versions on the After page: step 8.
