# Step 2 — Resizable log columns

## Goal

The borders between the log's Subject, Author, Date and Hash columns can be dragged. Each column resizes on its own and keeps a minimum width. The widths persist as a global preference.

## Files affected

| File | Change |
|---|---|
| `web/js/log-columns.js` | New pure module: defaults, stored-value validation, the widths for an available width, and the drag rule |
| `web/test/log-columns.test.js` | New: the module's tests |
| `web/js/log-view.js` | Three border handles in the header; header and rows share one grid template; `setColumns` and `onColumnsChange` |
| `web/css/app.css` | The header and rows take their columns from a custom property on the log; the handles' hit area and `col-resize` cursor |
| `web/js/main.js` | Applies `prefs.global.logColumns` on load and when a page is shown again; saves it when a drag ends or a reset happens |
| `README.md` | The usage paragraph on pane sizes says the log's columns resize by dragging their header borders, and that a double-click restores them |

## Change surface

### `log-columns.js`

```js
/** The fixed columns' default widths in CSS pixels: today's 10rem, 8.5rem and 4.6rem. */
export const DEFAULT_COLUMNS = { author: 160, date: 136, hash: 74 };

/** The stored widths with each missing, non-finite or non-positive value replaced by its default and each value under its minimum raised to it. */
export function storedColumns(value) // → { author, date, hash }

/** Every column's width when the four columns share `available` pixels (gaps and padding already taken off). */
export function columnWidths(stored, available) // → { subject, author, date, hash }

/** The stored widths after border `index` (0 Subject|Author, 1 Author|Date, 2 Date|Hash) moves `delta` pixels from where a drag started. */
export function dragBorder(stored, available, index, delta) // → { author, date, hash }
```

Example call site, in the log view's pointer move:

```js
columns = dragBorder(startColumns, availableWidth(), Number(handle.dataset.border), event.clientX - startX);
```

**Rules (the decision):**
1. **Minimums:** Subject 120 px, Author 48, Date 64, Hash 48. Below their content's width, cells ellipsize as they do today.
2. **Widths for the available space:**
   - Subject takes what Author, Date and Hash leave.
   - When that is under Subject's minimum, the three fixed columns shrink in proportion to their stored widths, each down to its minimum, until Subject reaches its own.
   - When even the minimums don't fit, every column sits at its minimum and the row clips on the right, as a too-narrow log does today.
3. **Drag:**
   - A drag starts from the widths shown, which may be shrunk.
   - Moving a border by `delta` widens the column on its left by `delta` and narrows the one on its right by as much. For border 0, Subject is the remainder, so only Author changes.
   - The movement is clamped so neither column goes under its minimum.
   - The result is what gets stored.
4. **Reset:** a double-click on any border stores `DEFAULT_COLUMNS`.

### Log view

- `createLogView(root, { …, onColumnsChange })`: `onColumnsChange({ author, date, hash })` runs once a drag ends, and on a reset.
- The returned view gains `setColumns(stored)`. It applies `storedColumns(stored)` and lays out again. The view lays out again when the log resizes, as it already watches the subject column.
- **States:**
  - At rest, the handles show only as the `col-resize` cursor over the column gaps.
  - While dragging, text selection is off (as `.panes.resizing` does) and the graph redraws for Subject's new width.
  - Right-clicking a handle does nothing.

### Stored preference

- `prefs.global.logColumns`: `{ author: number, date: number, hash: number }`, in CSS pixels.
- Written through `setPrefs { global: { logColumns } }`. A failure shows the notice "The column widths couldn't be saved: <message>".
- With no value, or older builds' prefs, the defaults apply. Older builds ignore the key.

## Verification

- `node --test web/test/log-columns.test.js`:
  - `storedColumns`: missing, string, `NaN`, negative and below-minimum values;
  - `columnWidths`:
    - defaults at a wide width;
    - Subject as the remainder;
    - proportional shrinking at a narrow width;
    - every column at its minimum below the minimums' sum;
  - `dragBorder`:
    - each border in both directions;
    - clamping at the left and the right column's minimum;
    - border 0 clamped by Subject's minimum;
    - a drag that starts from shrunk widths stores them.
- `node --test 'web/test/**/*.test.js'` still passes.
- Mock-mode review (`scripts/dev.sh`, `?mock`):
  - drag each border, including past each minimum;
  - narrow the browser window until the fixed columns shrink, then widen it again;
  - double-click to reset;
  - reload the page: the widths survive through the mock's session-stored prefs;
  - the graph stays aligned with the rows after each change.
