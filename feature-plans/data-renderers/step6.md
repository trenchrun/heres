# Step 6: the settings model

## Goal

Pure modules turn a JSON or YAML file's whole-file patch into the list of changed settings the Settings view draws. Each changed setting has its path, its old and new values, any inline word changes, and the patch rows of its lines. JSON and YAML read into one tree shape with each node's lines. `notebook.js` reads notebooks through the same JSON reader in step 8. Nothing is drawn yet.

## Files affected

| File | Change |
|---|---|
| `web/js/json-document.js` | New: JSON, with comments and trailing commas, into a tree with lines |
| `web/test/json-document.test.js` | New |
| `web/js/yaml-document.js` | New: the YAML subset into the same tree |
| `web/test/yaml-document.test.js` | New |
| `web/js/settings-diff.js` | New: changed settings, their groups, colors and rows |
| `web/test/settings-diff.test.js` | New |
| `web/test/settings-diff-bench.test.js` | New: the 1 MiB timings |

## Change surface

### The tree, shared by both readers

```js
/** @typedef {[number, number]} Lines   first and last line, from 1 */
/** @typedef {{ type: 'object', entries: { key: string, keyLines: Lines, value: SettingsNode }[], lines: Lines }
             | { type: 'array', items: SettingsNode[], lines: Lines }
             | { type: 'string', value: string, lines: Lines } | { type: 'number', value: number, text: string, lines: Lines }
             | { type: 'boolean', value: boolean, lines: Lines } | { type: 'null', lines: Lines }} SettingsNode */
```

- A number keeps its source text, which the view shows and which compares integers beyond 2⁵³.
- A duplicate key keeps its last value, as `JSON.parse` does.
- A container's `lines` run from its opening to its closing line. In YAML, they run from its first entry or item to its last.

### `json-document.js`

```js
/** Parses JSON, also taking `//` and `/* */` comments and trailing commas, into a tree; throws a SettingsError with the reason and line. */
export function parseJsonDocument(text);

/** An error reading a settings document: `reason` names what was expected, `line` where. Shared with yaml-document.js. */
export class SettingsError extends Error {}
```

- It reads strings with every JSON escape, surrogate pairs included, and numbers by JSON's grammar.
- A byte order mark is dropped.
- It refuses anything else with its line: an unclosed string or container, a missing comma or colon, a bare word, text after the value, an empty document.
- It's a single pass with no recursion limit beyond the call stack: it refuses nesting deeper than 1,000 with a reason, rather than overflowing.

### `yaml-document.js`

```js
/** Parses the YAML subset into a tree; throws a SettingsError naming the line and the unsupported construct or the error. */
export function parseYamlDocument(text);
```

- The subset and scalar types are the summary's **The YAML subset**.
- **Refusal reasons** name the construct: "a second document", "a complex key", "a tab used for indentation", "a plain scalar over several lines", "a quoted scalar over several lines", "a directive", "an alias to an unknown anchor". Malformed input gets "bad indentation" or "an unclosed flow collection".
- **Lines.**
  - An alias's node keeps the anchor's value, with the alias's own lines.
  - A `<<` merge adds the merged mapping's entries that the mapping doesn't set itself, with the merge line as their lines.
  - A block scalar's lines run from its indicator to its last content line.
- An empty document is a `null` node.

### `settings-diff.js`

```js
/** @typedef {{ key: string } | { index: number, identity: string|null }} PathSegment   index from 0 */
/** @typedef {{ type: 'string'|'number'|'boolean'|'null', text: string, color: string|null }} Scalar */
/** @typedef {{ type: 'object'|'array', leaves: { path: PathSegment[], value: Scalar }[], count: number }} Group   at most 20 leaves; count of all */
/** @typedef {{ op: 'changed'|'added'|'removed', path: PathSegment[], old: Scalar|Group|null, new: Scalar|Group|null,
               inline: Segment[]|null, rows: number[] }} SettingsEntry */
/** @typedef {{ changed: number, added: number, removed: number }} SettingsCounts */

/** A JSON or YAML file's changed settings from its whole-file patch: `{ whole: false }`, `{ whole: true, error }` naming side, reason and line,
    or `{ whole: true, status, formattingOnly, entries, counts }`. */
export function settingsDiff(file, path);
/** Consecutive entries under the same parent path, each group with that parent: what the view draws under one heading. */
export function groupEntries(entries);
/** The entry whose rows hold a hunk row, or null. */
export function entryOfRow(entries, row);
/** A CSS color a string value is, or null: #rgb, #rgba, #rrggbb, #rrggbbaa, or rgb(), rgba(), hsl(), hsla() with numbers and percents. */
export function colorOf(text);
```

- **Reading.** The reader is `parseYamlDocument` for `yaml` and `yml`, else `parseJsonDocument`. Both read `wholeSides(file)`'s sides.
- **Status.** `status` is `added` or `removed` for a file with one side. Its entries are then every leaf of that side, with that `op`, in document order, and no `Group`. Otherwise it's `changed`.
- **Formatting only.** `formattingOnly` is true when there are no entries but the sides' texts differ.
- **Scalars.** A string's `text` is the string, a number's its source text, a boolean `true` or `false`, null `null`. `color` is `colorOf(text)` for strings, else null.
- **Inline changes.** `inline` holds `editSegments` of two changed strings when either is over 60 characters or holds a line break; else it's null.
- **Identity.** A segment's `identity` is the item's identity value, as text, when its array pairs by identity (summary rule 4.1).
- **Counts.** `counts` count the entries by `op`.

The rules are the summary's **The settings diff**.

Intended use, in step 7:

```js
const settings = settingsDiff(findPatch(parsePatch(diff), change.path), change.path);
```

## Verification

`node --test web/test/json-document.test.js web/test/yaml-document.test.js web/test/settings-diff.test.js web/test/settings-diff-bench.test.js`:

- **`json-document`:**
  - every value type, with their lines;
  - nested containers' lines;
  - escapes and surrogate pairs;
  - comments of both kinds;
  - trailing commas;
  - a BOM;
  - duplicate keys;
  - big integers keeping their text;
  - each refusal with its line;
  - 1,001 levels of nesting refused.
- **`yaml-document`:**
  - each row of the subset's Read column: block mappings and sequences, compact `- key:` maps, the three scalar styles and their escapes, both block scalars with each chomping and an explicit indentation, nested flow collections over lines, anchors, aliases, merges, tags, comments, `---` and `...`;
  - the core schema's types, `~` and empty values;
  - every refusal of the Refused column, with its line and reason;
  - lines for each node kind.
- **`settings-diff`, on small documents:**
  - each rule: key order ignored, numbers by value, `1.0` against `1`;
  - arrays by identity, with each identity key and a non-unique one falling back to order;
  - arrays of scalars and of objects by order;
  - a type change;
  - added and removed groups, cut at 20 leaves;
  - the removed entries' order;
  - inline segments for long and multi-line strings;
  - formatting only;
  - added and removed files;
  - `groupEntries`;
  - `entryOfRow` on a key's row, a value's row, and a row in no entry;
  - `colorOf` for each accepted form and for near misses (`#ggg`, `rgb(1,2)`, `red`).
- **`settings-diff`, on the `data` set's recorded patches:**
  - Raise cat prices and add Premium: the price, the color with both swatches' colors, the plan added by `id` as a group, the key removed;
  - Retitle the site and tidy settings:
    - the YAML title;
    - the nav item named by its `name`;
    - the folded block scalar's inline change;
    - the value under a merge;
    - the JSONC value changed, its comment and trailing comma making no entry;
  - Add breeds and a deploy file: `deploy/app.yaml`'s error, "a second document" with its line.
- **`settings-diff-bench`:** a generated 1 MiB JSON document, and a 1 MiB YAML one, each with about 20,000 settings and one in 100 changed, each go through `settingsDiff` in under 300 ms. Each takes the fastest of three runs after a warm-up. If one can't, step 7's limit is lowered until a file at the limit passes, and the summary follows.

## Left to later steps

The counts line, labels, swatches and drawing: step 7. Notebooks reading through `parseJsonDocument`: step 8.
