# Step 4: Showing pictures in the page

## Goal

The Website view shows versions' pictures on its sides, in every state the summary's table names, reviewed in mock mode.

## Files affected

| File | Change |
|---|---|
| `web/js/site-preview.js` | A picture's side: its URL, and frames with one |
| `web/js/site-source.js` | `siteState` with pictures |
| `web/js/site-view.js` | The sides' labels, the layout controls and the messages |
| `web/js/main.js` | Loads each side's pictures; picks what shows |
| `web/js/words.js` | The words, in both vocabularies |
| `web/js/bridge.js` | The mock's picture sides and `?pictures=` |
| `web/css/app.css` | The label's picture mark |
| `web/test/site-preview.test.js` | URLs and frames |
| `web/test/site-source.test.js` | The states |
| `web/test/bridge.test.js` | The mock's replies |
| `docs/development.md` | `?pictures=` |

## Change surface

### A picture's side

`Side` gains `{ pictures: string }`, the version's hash. `previewURL` gives `heres-picture://<hash><address>`, without the address's fragment. `framesRequest` needs no folder when After is a server or pictures.

### The states

`siteState` takes `pictures`, the result of `pictureSides`, and its state gains `pictures`. A site from files never shows them. The lookup's states give way to pictures only when After's version has some.

### The view

| Shown | Behaviour |
|---|---|
| Live After, Before with pictures | Two sides, with the layout and width controls |
| Live After, no pictures | As today: After alone |
| Pictures on both sides, or After alone | As a static site |
| A side whose version lacks the page | The side says "Heres has no picture of this page in this version", and the failure's reason when there is one |
| `notLive`, `noServer` | Today's text, then "With Version pictures on, Heres takes pictures of each version's pages while its server runs"; "Turn on Version pictures in Settings" instead when it's off |

- A side with a picture is labelled "Picture" with the time it was taken, and "Cut: the page is longer" when it's cut at the shown width.
- Reload is disabled when no side is live. Show the site now stays offered with pictures when the version isn't live.
- The picker lists `picturedPages`. The start page is the first changed page with a picture on either side, else today's rule.
- A side's address is known even when it has no picture, so the picker and comments work on it.

### Loading the pictures

`main.js` requests `sitePictures` for the shown sides' versions while the view is open and the tool is on. It keeps the replies by version, updates one when a run keeps a picture, and drops them when the worktree is shown again. A failed request shows as a notice, and the side as having none.

### Mock mode

- A picture side's box names its URL, as a live side's does.
- `?pictures=none`: no version has pictures. `?pictures=failed`: the newest version's pages failed, with a reason.
- Any other value is an error, as for `?server=`.

## Verification

- `node --test`: a picture's URL with a query and a fragment; frames of live beside pictures; `siteState` for each row of the summary's table, with a folder chosen, with the tool off, and while the lookup runs or fails.
- Mock-mode review of `?mock=nextsite&mode=product`:
  - the uncommitted changes, and each version, "Clearer prices" at `/about` among them for a missing page;
  - with `&server=none`, and with each `&pictures=` value;
  - side by side and One at a time, Desktop and Phone, light and dark;
  - Engineering mode with `&on=sitePreview`: no pictures, and the text on turning them on.
- `?mock=website&mode=product` looks as before.

## Left for later

In the app, a picture's side is refused until step 5.
