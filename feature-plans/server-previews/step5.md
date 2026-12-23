# Step 5: Comments on a server's page

## Goal

The user comments on a live page as on a static one: on the page, on selected text, or on a pin. The agent gets the address and what was marked, without a file, and knows to search for it. The docs describe the finished feature.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/Review.swift` | A page comment may have no file |
| `Tests/GitCoreTests/ReviewTests.swift` | The rule |
| `Tests/CLITests/ReviewOutputTests.swift` | The output without a file |
| `web/js/site-comments.js` | A server page's fields, and a side's comments by address |
| `web/js/main.js` | Makes, shows and steps to them |
| `web/js/site-view.js` | Pin and Comment for a server's site |
| `web/js/bridge.js` | The mock's heading on a server's page |
| `web/test/site-comments.test.js` | The added cases |
| `web/test/review-message.test.js` | The message without a file |
| `plugin/skills/heres/rendered.md` | How to act on one |
| `docs/cli.md` | `file` may be absent |
| `README.md` | Product mode and Privacy |
| `docs/modes-roadmap.md` | Website previews, where the implementation differs from it |

## Change surface

### The review's rule

`ReviewComment` requires a file unless it has a `page`. Without a file:

- `lines` and `diffLines` are refused, as they need a file;
- `side` stays required, and `element` still requires the page;
- the coded form leaves `file` out, and decoding accepts that.

A comment with neither is refused with "is required for a comment without a page".

### The page

```js
/** What identifies a side's page for its comments: the served file, or a server page's address without its fragment; null while neither is known. */
export function sidePage({ file, address, live })            // { file: string } | { page: string } | null
```

- `pageCommentFields` takes `sidePage`'s result in place of `file`. A server's page gives `{ page, side: 'new' }`, with the quote and element, and no file or lines. The refusal for an address not in the version stays for files.
- `commentsOnSide` takes it too. A server's page shows the comments that have no file and the same `page`, older ones included. Queries count: `/quotes?pet=cat` isn't `/quotes`.
- Pins, their reveal, the screenshot and "changed since" work as today.
- Outside the Website view, the card is in the details, labelled with its page. Stepping to it opens the view at its address when its place is live, else shows its place and card.

Example call site:

```js
const place = sidePage({ file: view.files[side], address: view.current[side], live: source === 'server' });
```

### What agents read

`rendered.md` gains, within its 4,000-byte cap: a comment with `page` and no `file` is on a page the project's server built. Search the project for the quote's words or the element's classes and id, starting from the route's file, and don't expect the HTML to be in one file.

### Docs

- **`docs/cli.md`:** `file` is absent on such a comment.
- **README, Product mode:** a site that needs a server shows live while it runs, beside the before and after of a static one. **Privacy:** with the Website view open, Heres asks the site servers running on your Mac for their first page, to find the site's.
- **`docs/modes-roadmap.md`:** "Sites that need a server" matches what was built.

## Tests retired

`ReviewTests`' case that a comment without a file is refused changes to one without a file and a page, since the rule it stated is the one this step changes.

## Verification

- `swift test`: a page comment without a file round-trips; one with lines, without a side, or without a page is refused; `heres review` prints it; the skill's cap.
- `node --test`: the fields for a page, a selection and a pin; comments by address, with a query and with an older version's; files' comments unchanged; the copied message.
- Mock-mode review of `?mock=nextsite&mode=product`: Comment, Pin, a selection with `&previewSelection=after:<text>`, stepping with the view closed, and Copy Review as Message. On a server's page, the mock pins and selects in a fixed heading, as it has no file to read one from.
- **Launch, asked first:** on step 4's scratch Vite site, a pin with a screenshot is sent, `heres review` prints its page, quote and element without a file, and a reply shows on its card.
