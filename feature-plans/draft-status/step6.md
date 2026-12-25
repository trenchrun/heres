# Step 6: The timeline and the card

## Goal

Online drafts and New online show on the timeline, and the selected version's card says where the version is.

## Files affected

- `web/js/main.js`: the requests, the layout's new input, the card's line, the menus.
- `web/js/timeline-view.js`: headers of the new kinds of track.
- `web/js/details-view.js`: the status line.
- `web/js/words.js`: tooltips and the failure's notice.
- `web/js/bridge.js`: the mock's failure state.
- The stylesheets of the timeline and the card.
- Tests: `bridge.test.js`, `words.test.js` where the vocabulary test needs it.
- `docs/settings.md`, `docs/development.md`, README.

## Change surface

**Requests.** While the timeline is chosen and either tool is on:

- `combinedDrafts`, with `draftTips`' params, after a load. Its reply is kept by its params, and asked again only when they change. The timeline shows without online drafts until it arrives, then once with them.
- With Draft status on, `entries` at the main branch's tip, kept by hash, for whether the folder is a website: `detectRoot` finds a root, a `package.json` builds a site by the preview's own rule, or the user chose a site folder.

**The layout's input.** With both tools off, `layoutTimeline` gets no `online`, and the timeline is today's. With Draft status alone, `shown` is false.

**Failure.** One notice, "Heres couldn't check which drafts are combined: {error}", not repeated for the same params. Online drafts then stay hidden, and the status line shows only for versions a main branch reaches. A failed `entries` counts as not a website.

**Track headers.**

| Track | Header | Tooltip | Click | Menu |
|---|---|---|---|---|
| New online | New online | "Versions in the online copy that aren't in this folder yet. Get Latest brings them in." | — | none |
| Online draft | its name | "A draft in the online copy, {branch}. It isn't in a folder on this Mac." | — | the remote branch's existing menu, filtered by tools as today |

The rest of a card (selection, keys, changes, preview, comments, its menu) works as for any version. The tooltip names Get Latest only while that tool is on.

**The status line.** On the selected version's card, after When: a row titled Status, with `placeText`. No row for null. The commit pane has none.

**The pinned note.** "Not on the timeline: only a tag or a draft in the online copy reaches this version." stays true for branches beyond the 12, and doesn't change.

**Mock.** `?combinedError` fails `combinedDrafts`.

## Verified by

- `node --test` on the files changed.
- Mock-mode review:
  - `?mock=website&mode=product`: New online, Claude's cloud draft starting from it, Ana's online draft, no track for the squash-combined one; the three status texts; the cloud draft's card with its replies and its website preview.
  - `?mock=app&mode=product`: "Not online yet", and "main version" wording.
  - `?mock=website&mode=product&off=onlineDrafts` and `&off=draftStatus`: each alone.
  - `?mock=website&mode=product&combinedError`: the notice, and today's timeline.
  - `?mock=website` in Engineering mode: unchanged.
- `docs/settings.md` says what "part of your site" means: the online main branch has the version, and Heres can't see whether the host published it.
