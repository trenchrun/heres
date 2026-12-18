/** Lists a JSON or YAML file's changed settings from its whole-file patch: each with its path, values, inline changes and hunk rows. */

import { parseJsonDocument, SettingsError } from './json-document.js';
import { wholeSides } from './prose-diff.js';
import { editScript, editSegments } from './word-diff.js';
import { fill } from './words.js';
import { parseYamlDocument } from './yaml-document.js';

/** @typedef {import('./json-document.js').SettingsNode} SettingsNode */
/** @typedef {{ op: 'equal'|'delete'|'insert', old?: [number, number], new?: [number, number] }} Segment */
/** @typedef {{ key: string } | { index: number, identity: string|null, old: number|null, new: number|null }} PathSegment
               index: `new ?? old`; old, new: the item's position from 0 on each side, null on a side without it */
/** @typedef {{ type: 'string'|'number'|'boolean'|'null', text: string, color: string|null }} Scalar */
/** @typedef {{ type: 'object'|'array', leaves: { path: PathSegment[], value: Scalar }[], count: number }} Group   at most 20 leaves; count of all */
/** @typedef {{ op: 'changed'|'added'|'removed', path: PathSegment[], old: Scalar|Group|null, new: Scalar|Group|null,
               inline: Segment[]|null, rows: number[] }} SettingsEntry */
/** @typedef {{ changed: number, added: number, removed: number }} SettingsCounts */

const YAML_PATH = /\.ya?ml$/i;
const IDENTITY_KEYS = ['id', 'key', 'name', 'slug', 'title'];
const MAX_LEAVES = 20;
const MAX_SHORT = 60;
const MAX_EDITS = 2000;
const INTEGER = /^[-+]?(?:\d+|0x[0-9A-Fa-f]+|0o[0-7]+)$/;
const HEX_COLOR = /^#(?:[0-9A-Fa-f]{3,4}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})$/;
const COLOR_NUMBER = String.raw`[-+]?(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?%?`;
const COMMA_COLOR = new RegExp(String.raw`^(?:rgba?|hsla?)\(\s*${COLOR_NUMBER}(?:\s*,\s*${COLOR_NUMBER}){2}(?:\s*,\s*${COLOR_NUMBER})?\s*\)$`, 'i');
const SPACE_COLOR = new RegExp(String.raw`^(?:rgba?|hsla?)\(\s*${COLOR_NUMBER}(?:\s+${COLOR_NUMBER}){2}(?:\s*\/\s*${COLOR_NUMBER})?\s*\)$`, 'i');

/** A settings file's changes from its patch: `{ whole: true, status, formattingOnly, entries, counts }`, `{ whole: true, error }` or `{ whole: false }`. */
export function settingsDiff(file, path) {
  const sides = wholeSides(file);
  if (sides === null) return { whole: false };
  const parse = YAML_PATH.test(path) ? parseYamlDocument : parseJsonDocument;
  const present = ['old', 'new'].filter((side) => (side === 'old' ? file.oldPath : file.newPath) !== null);
  const trees = {};
  for (const side of present) {
    try {
      trees[side] = parse(sides[side].text);
    } catch (error) {
      if (!(error instanceof SettingsError)) throw error;
      return { whole: true, error: { side, reason: error.reason, line: error.line } };
    }
  }
  const rowsOf = { old: sides.old.rows, new: sides.new.rows };
  const entries = [];
  let status = 'changed';
  if (present.length === 1) {
    const [side] = present;
    status = side === 'new' ? 'added' : 'removed';
    for (const leaf of leaves({ node: trees[side], keyLines: null }, [], side)) {
      const value = scalarOf(leaf.node);
      const rows = sorted(rowsAt(rowsOf[side], leaf));
      entries.push({ op: status, path: leaf.path, old: side === 'old' ? value : null, new: side === 'new' ? value : null, inline: null, rows });
    }
  } else {
    compare({ node: trees.old, keyLines: null }, { node: trees.new, keyLines: null }, [], { rowsOf, entries });
  }
  const counts = { changed: 0, added: 0, removed: 0 };
  for (const entry of entries) counts[entry.op]++;
  const formattingOnly = status === 'changed' && entries.length === 0 && sides.old.text !== sides.new.text;
  return { whole: true, status, formattingOnly, entries, counts };
}

/** Consecutive entries under the same parent path, each group with that parent: what the view draws under one heading. */
export function groupEntries(entries) {
  const groups = [];
  let last = null;
  for (const entry of entries) {
    const parent = entry.path.slice(0, -1);
    const key = JSON.stringify(parent);
    if (key === last) groups.at(-1).entries.push(entry);
    else groups.push({ parent, entries: [entry] });
    last = key;
  }
  return groups;
}

/** The entry whose rows hold a hunk row, or null. */
export function entryOfRow(entries, row) {
  return entries.find((entry) => entry.rows.includes(row)) ?? null;
}

/** The counts line in the window's words, such as "3 settings changed, 1 added"; '' when nothing changed. */
export function countsText(counts, words) {
  const parts = [];
  for (const name of ['changed', 'added', 'removed']) {
    if (counts[name] === 0) continue;
    // only the first part names settings
    const text = parts.length === 0 ? words.settings[name] : words.settings[name === 'added' ? 'alsoAdded' : 'alsoRemoved'];
    parts.push(fill(text, { count: counts[name] }));
  }
  return parts.join(', ');
}

/** A path's labels: keys as written, items by their identity, else "item 3" in plain words or "[2]" in git terms. */
export function pathLabels(path, words) {
  const first = Number(words.settings.firstItem);
  return path.map((segment) => {
    if ('key' in segment) return segment.key;
    return segment.identity ?? fill(words.settings.item, { position: segment.index + first });
  });
}

/** A CSS color a string value is, or null: #rgb, #rgba, #rrggbb, #rrggbbaa, or rgb(), rgba(), hsl(), hsla() with numbers and percents. */
export function colorOf(text) {
  return HEX_COLOR.test(text) || COMMA_COLOR.test(text) || SPACE_COLOR.test(text) ? text : null;
}

// rules 3 to 6 on two values, each `{ node, keyLines }`: entries for what changed beneath them, in the new document's order
function compare(before, after, path, out) {
  const [a, b] = [before.node, after.node];
  if (a.type === 'object' && b.type === 'object') {
    const byKey = new Map(a.entries.map((entry, index) => [entry.key, index]));
    const oldOf = b.entries.map((entry) => byKey.get(entry.key) ?? -1);
    for (const [oldIndex, newIndex] of merged(a.entries.length, oldOf)) {
      const [oldEntry, newEntry] = [a.entries[oldIndex ?? -1], b.entries[newIndex ?? -1]];
      const value = (entry) => entry && { node: entry.value, keyLines: entry.keyLines };
      visit(value(oldEntry), value(newEntry), [...path, { key: (newEntry ?? oldEntry).key }], out);
    }
  } else if (a.type === 'array' && b.type === 'array') {
    const identity = identityKey([a.items, b.items]);
    const oldOf = identity === null ? byOrder(a.items, b.items) : byIdentity(a.items, b.items, identity);
    for (const [oldIndex, newIndex] of merged(a.items.length, oldOf)) {
      const value = (items, index) => (index === null ? undefined : { node: items[index], keyLines: null });
      const segment = {
        index: newIndex ?? oldIndex, identity: identityOf(b.items[newIndex ?? -1] ?? a.items[oldIndex], identity), old: oldIndex, new: newIndex,
      };
      visit(value(a.items, oldIndex), value(b.items, newIndex), [...path, segment], out);
    }
  } else if (canonical(a) !== canonical(b)) {
    out.entries.push(entry('changed', path, before, after, out.rowsOf));
  }
}

function visit(oldValue, newValue, path, out) {
  if (oldValue === undefined) out.entries.push(entry('added', path, null, newValue, out.rowsOf));
  else if (newValue === undefined) out.entries.push(entry('removed', path, oldValue, null, out.rowsOf));
  else compare(oldValue, newValue, path, out);
}

function entry(op, path, before, after, rowsOf) {
  const [oldValue, newValue] = [before && shownValue(before.node, 'old'), after && shownValue(after.node, 'new')];
  const rows = [...(before ? rowsAt(rowsOf.old, before) : []), ...(after ? rowsAt(rowsOf.new, after) : [])];
  const inline = isLongString(before?.node, after?.node) ? editSegments(before.node.value, after.node.value) : null;
  return { op, path, old: oldValue, new: newValue, inline, rows: sorted(rows) };
}

function sorted(rows) {
  return [...new Set(rows)].sort((x, y) => x - y);
}

function isLongString(a, b) {
  if (a?.type !== 'string' || b?.type !== 'string') return false;
  return [a.value, b.value].some((text) => text.includes('\n') || (text.length > MAX_SHORT && [...text].length > MAX_SHORT));
}

// the hunk rows of a value's key line and its own lines on one side
function rowsAt(rows, { node, keyLines }) {
  const result = keyLines === null ? [] : rows.slice(keyLines[0] - 1, keyLines[1]);
  return [...result, ...rows.slice(node.lines[0] - 1, node.lines[1])];
}

function shownValue(node, side) {
  if (node.type !== 'object' && node.type !== 'array') return scalarOf(node);
  const shown = [];
  let count = 0;
  for (const leaf of leaves({ node, keyLines: null }, [], side)) {
    if (shown.length < MAX_LEAVES) shown.push({ path: leaf.path, value: scalarOf(leaf.node) });
    count++;
  }
  return { type: node.type, leaves: shown, count };
}

function scalarOf(node) {
  if (node.type === 'string') return { type: 'string', text: node.value, color: colorOf(node.value) };
  if (node.type === 'number') return { type: 'number', text: node.text, color: null };
  if (node.type === 'boolean') return { type: 'boolean', text: String(node.value), color: null };
  return { type: 'null', text: 'null', color: null };
}

// a side's value's scalars in document order, each with its path from the value and its key's lines
function* leaves(value, path, side) {
  const { node } = value;
  if (node.type === 'object') {
    for (const entry of node.entries) yield* leaves({ node: entry.value, keyLines: entry.keyLines }, [...path, { key: entry.key }], side);
  } else if (node.type === 'array') {
    const identity = identityKey([node.items]);
    for (const [index, item] of node.items.entries()) {
      const segment = { index, identity: identityOf(item, identity), old: side === 'old' ? index : null, new: side === 'new' ? index : null };
      yield* leaves({ node: item, keyLines: null }, [...path, segment], side);
    }
  } else {
    yield { path, ...value };
  }
}

// rule 4.1: the first identity key every item of every list has with a scalar value, unique within each list; null when none
function identityKey(lists) {
  if (!lists.some((items) => items.length > 0) || !lists.every((items) => items.every((item) => item.type === 'object'))) return null;
  return IDENTITY_KEYS.find((key) => lists.every((items) => {
    const values = new Set();
    for (const item of items) {
      const value = valueAt(item, key);
      if (value === undefined || value.type === 'object' || value.type === 'array') return false;
      values.add(canonical(value));
    }
    return values.size === items.length;
  })) ?? null;
}

function identityOf(item, key) {
  return key === null ? null : scalarOf(valueAt(item, key)).text;
}

function valueAt(object, key) {
  return object.entries.find((entry) => entry.key === key)?.value;
}

// rule 4.1: each new item's partner by its identity value, -1 for added items
function byIdentity(oldItems, newItems, key) {
  const byValue = new Map(oldItems.map((item, index) => [canonical(valueAt(item, key)), index]));
  return newItems.map((item) => byValue.get(canonical(valueAt(item, key))) ?? -1);
}

// rule 4.2: equal items kept by the shortest edit script, then removed and added items between them paired k-th with k-th when alike
function byOrder(oldItems, newItems) {
  const ids = new Map();
  const keys = (items) => items.map((item) => {
    const key = canonical(item);
    if (!ids.has(key)) ids.set(key, ids.size);
    return ids.get(key);
  });
  const oldOf = new Array(newItems.length).fill(-1);
  const pairGap = (removed, added) => {
    for (let k = 0; k < Math.min(removed.length, added.length); k++) {
      if (kindOf(oldItems[removed[k]]) === kindOf(newItems[added[k]])) oldOf[added[k]] = removed[k];
    }
  };
  const script = editScript(keys(oldItems), keys(newItems), MAX_EDITS);
  if (script === null) {
    pairGap([...oldItems.keys()], [...newItems.keys()]);
    return oldOf;
  }
  let [oldIndex, newIndex, removed, added] = [0, 0, [], []];
  while (oldIndex < oldItems.length || newIndex < newItems.length) {
    if (oldIndex < oldItems.length && script.removed[oldIndex]) {
      removed.push(oldIndex++);
    } else if (newIndex < newItems.length && script.added[newIndex]) {
      added.push(newIndex++);
    } else {
      pairGap(removed, added);
      [removed, added] = [[], []];
      oldOf[newIndex++] = oldIndex++;
    }
  }
  pairGap(removed, added);
  return oldOf;
}

function kindOf(node) {
  return node.type === 'object' || node.type === 'array' ? node.type : 'scalar';
}

// rule 6: pairs and added values in the new order, each removed value after the value paired with its nearest paired old predecessor
function merged(oldCount, oldOf) {
  const newOf = new Array(oldCount).fill(-1);
  oldOf.forEach((match, index) => {
    if (match !== -1) newOf[match] = index;
  });
  const removedAfter = new Map();
  let anchor = -1;
  newOf.forEach((match, index) => {
    if (match !== -1) anchor = match;
    else if (removedAfter.has(anchor)) removedAfter.get(anchor).push(index);
    else removedAfter.set(anchor, [index]);
  });
  const result = [];
  const removed = (key) => {
    for (const index of removedAfter.get(key) ?? []) result.push([index, null]);
  };
  removed(-1);
  oldOf.forEach((match, index) => {
    result.push([match === -1 ? null : match, index]);
    if (match !== -1) removed(index);
  });
  return result;
}

const canonicalTexts = new WeakMap();

// rule 2: a text equal for equal values: objects by sorted keys, numbers by value, and integers by their digits
function canonical(node) {
  if (node.type === 'object' || node.type === 'array') {
    if (canonicalTexts.has(node)) return canonicalTexts.get(node);
    const text = node.type === 'array'
      ? `[${node.items.map(canonical).join(',')}]`
      : `{${node.entries.map((entry) => `${JSON.stringify(entry.key)}:${canonical(entry.value)}`).sort().join(',')}}`;
    canonicalTexts.set(node, text);
    return text;
  }
  if (node.type === 'string') return JSON.stringify(node.value);
  if (node.type === 'number') {
    if (INTEGER.test(node.text)) return String(bigInteger(node.text));
    return Number.isInteger(node.value) ? String(BigInt(node.value)) : String(node.value);
  }
  return node.type === 'boolean' ? String(node.value) : 'null';
}

function bigInteger(text) {
  const negative = text[0] === '-';
  const digits = BigInt(text.replace(/^[-+]/, ''));
  return negative ? -digits : digits;
}
