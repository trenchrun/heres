/** Merges a prose file's old and new blocks, from its whole-file patch or from two sides' leaves, into one sequence with inline changes and folds. */

import { parseDocument } from './markdown-document.js';
import { shownTextLeaves } from './shown-text.js';
import { textPatch } from './text-patch.js';
import { translationLeaves, TranslationError } from './translations.js';
import { diffTokens, editSegments, MIN_SIMILARITY } from './word-diff.js';

/** @typedef {import('./markdown.js').Run} Run */
/** @typedef {import('./markdown-document.js').Leaf} Leaf */
/** @typedef {{ op: 'equal'|'delete'|'insert', runs: Run[] }} Segment */
/** @typedef {{ kind: 'unchanged', block: Leaf, rows: number[] }
             | { kind: 'changed', old: Leaf, new: Leaf, segments: Segment[] | null, cells: Segment[][] | null, formatting: boolean, rows: number[] }
             | { kind: 'removed' | 'added', block: Leaf, rows: number[] }
             | { kind: 'fold', items: Item[] }} Item */
/** @typedef {{ text: string, rows: number[] }} WholeSide   rows[n - 1]: the hunk row showing line n */

const MAX_PAIR_LENGTH = 20_000;
const CONTEXT = 2;
const MIN_FOLD = 4;
const BLANK = /^[ \t]*$/;
const WHITESPACE = /^\s*$/;
const PATH_READERS = { code: shownTextLeaves, translations: translationLeaves };
// the first of the private-use code points that stand for pictures' names in leafDiff's word diff
const PICTURE_TOKEN = 0xf0000;

/** Merges a prose file's old and new blocks from its whole-file patch; code and translation files are read by their path. */
export function proseDiff(file, kind, path = null) {
  const sides = wholeSides(file);
  if (sides === null) return { whole: false };
  const byPath = Object.hasOwn(PATH_READERS, kind);
  const read = { old: null, new: null };
  for (const side of ['old', 'new']) {
    const present = (side === 'old' ? file.oldPath : file.newPath) !== null;
    const parse = byPath ? (text) => (present ? PATH_READERS[kind](text, path) : []) : kind === 'markdown' ? parseDocument : parseText;
    try {
      read[side] = blocks(sides[side], parse);
    } catch (error) {
      if (!(error instanceof TranslationError)) throw error;
      return { whole: true, error: { side, reason: error.reason, line: error.line } };
    }
  }
  const items = mergedItems(file, read.old, read.new, { compare: segments, byKey: byPath });
  const every = (kind) => items.length > 0 && items.every((item) => item.kind === kind);
  return { whole: true, status: every('added') ? 'added' : every('removed') ? 'removed' : 'changed', items };
}

/** Merges two sides' leaves by the prose diff's rules through `textPatch` of their keys, one line per leaf, each picture one word; null for a missing side. */
export function leafDiff(oldLeaves, newLeaves) {
  const [oldSide, newSide] = [oldLeaves ?? [], newLeaves ?? []];
  const keys = (leaves) => leaves.map((leaf) => `${leafKey(leaf)}\n`).join('');
  const file = textPatch(keys(oldSide), keys(newSide));
  const sides = wholeSides(file);
  const items = mergedItems(file, blocks(sides.old, () => oldSide), blocks(sides.new, () => newSide), { compare: pictureSegments, byKey: false });
  return { whole: true, status: oldLeaves === null ? 'added' : newLeaves === null ? 'removed' : 'changed', items };
}

/** A leaf's key: one line of JSON of what shows of it, without its position, its paragraph number or a list's start. */
export function leafKey(leaf) {
  return JSON.stringify([
    leaf.type, leaf.level ?? null, leaf.header ?? null, leaf.info ?? null, leaf.text ?? null, leaf.containers.map(containerKey),
    leaf.runs?.map(runKey) ?? null, leaf.cells?.map((cell) => cell.map(runKey)) ?? null,
  ]);
}

/** A whole-file patch's two sides as texts, by rules 1 and 2; null when the patch doesn't hold the whole file, or is binary or a submodule. */
export function wholeSides(file) {
  if (file.binary || file.submodule || !holdsWholeFile(file.hunks)) return null;
  const sides = { old: { texts: [], rows: [] }, new: { texts: [], rows: [] } };
  (file.hunks[0]?.lines ?? []).forEach((line, row) => {
    const text = line.text.endsWith('\r') ? line.text.slice(0, -1) : line.text;
    for (const side of line.kind === '-' ? [sides.old] : line.kind === '+' ? [sides.new] : [sides.old, sides.new]) {
      side.texts.push(text);
      side.rows.push(row);
    }
  });
  const whole = ({ texts, rows }) => ({ text: texts.length === 0 ? '' : `${texts.join('\n')}\n`, rows });
  return { old: whole(sides.old), new: whole(sides.new) };
}

/** What a view shows in place of a model's items: 'none' when it has none, 'unchanged' when none changed, else null. */
export function emptyState(items) {
  if (items.length === 0) return 'none';
  return items.every((item) => item.kind === 'unchanged') ? 'unchanged' : null;
}

/** Folds the unchanged stretches more than two blocks from a change, keeping open each block that shows one of the rows in `keep` or is in `held`. */
export function foldItems(items, keep = [], held = new Set()) {
  if (items.every((item) => item.kind === 'unchanged')) return items;
  const kept = new Set(keep);
  const result = [];
  for (let at = 0; at < items.length; ) {
    if (items[at].kind !== 'unchanged') {
      result.push(items[at++]);
      continue;
    }
    let end = at;
    while (end < items.length && items[end].kind === 'unchanged') end++;
    // a run keeps two blocks at each end, whether a change or the document's edge bounds it
    const [first, last] = [at + CONTEXT, end - CONTEXT];
    result.push(...items.slice(at, Math.min(first, end)));
    let part = [];
    const close = () => {
      result.push(...(part.length >= MIN_FOLD ? [{ kind: 'fold', items: part }] : part));
      part = [];
    };
    for (let index = first; index < last; index++) {
      if (held.has(items[index]) || items[index].rows.some((row) => kept.has(row))) {
        close();
        result.push(items[index]);
      } else {
        part.push(items[index]);
      }
    }
    close();
    result.push(...items.slice(Math.max(first, last), end));
    at = end;
  }
  return result;
}

/** The index of the item showing a hunk row, else of the nearest item before it, else 0. */
export function itemOfRow(items, row) {
  let nearest = 0;
  let nearestRow = -1;
  for (let index = 0; index < items.length; index++) {
    for (const shown of rowsOf(items[index])) {
      if (shown === row) return index;
      if (shown < row && shown > nearestRow) [nearest, nearestRow] = [index, shown];
    }
  }
  return nearest;
}

function rowsOf(item) {
  return item.kind === 'fold' ? item.items.flatMap(rowsOf) : item.rows;
}

// the items of a whole-file patch's groups and the gaps between them, from each side's leaves; `how.compare` gives a changed pair's segments,
// and `how.byKey` compares a pair by what shows of it rather than by its source lines, and also groups the leaves on lines the line diff pairs
function mergedItems(file, oldSide, newSide, how) {
  const { groups, gaps } = grouped(file.hunks[0]?.lines ?? [], oldSide, newSide, how.byKey);
  const items = [];
  gaps.forEach((gap, index) => {
    items.push(...merged(gap.old, gap.new, true, how));
    if (index < groups.length) items.push(...merged(groups[index].old, groups[index].new, false, how));
  });
  return items;
}

function containerKey(container) {
  switch (container.type) {
    case 'list':
      return [container.type, container.ordered, container.style ?? null];
    case 'item':
      return [container.type, container.task];
    default:
      return [container.type];
  }
}

function runKey(run) {
  const { text, code, strong, em, underline, strike, link, image, placeholder } = run;
  return [text, code ?? false, strong ?? false, em ?? false, underline ?? false, strike ?? false, link ?? null,
    image === undefined ? null : [image.src, image.title, image.crc ?? null], placeholder ?? null, run.break ?? false];
}

// no hunk, or one starting at line 1 of each side, or 0 for an empty side
function holdsWholeFile(hunks) {
  if (hunks.length === 0) return true;
  if (hunks.length > 1) return false;
  const [{ oldStart, oldCount, newStart, newCount }] = hunks;
  return oldStart === (oldCount === 0 ? 0 : 1) && newStart === (newCount === 0 ? 0 : 1);
}

// a side's leaves, each with its rows and source lines, and the leaf index of each of the side's line numbers
function blocks({ text, rows }, parse) {
  const texts = text === '' ? [] : text.slice(0, -1).split('\n');
  const leafAt = new Int32Array(texts.length + 1).fill(-1);
  const leaves = parse(texts.join('\n')).map((leaf, index) => {
    const [first, last] = leaf.lines;
    for (let line = first; line <= last; line++) leafAt[line] = index;
    return { leaf, rows: rows.slice(first - 1, last), source: texts.slice(first - 1, last), group: -1 };
  });
  return { leaves, leafAt };
}

// plain text's paragraphs: runs of non-blank lines, kept with their line breaks
function parseText(text) {
  const leaves = [];
  let paragraph = null;
  text.split('\n').forEach((line, index) => {
    if (BLANK.test(line)) {
      paragraph = null;
    } else if (paragraph === null) {
      paragraph = { type: 'paragraph', runs: [{ text: line }], containers: [], lines: [index + 1, index + 1] };
      leaves.push(paragraph);
    } else {
      paragraph.runs[0].text += `\n${line}`;
      paragraph.lines[1] = index + 1;
    }
  });
  return leaves;
}

// the groups of leaves sharing context lines, or lines the line diff pairs when `paired`, in order, and the leaves in no group between each two
function grouped(lines, oldSide, newSide, paired) {
  const count = oldSide.leaves.length;
  const parent = Int32Array.from({ length: count + newSide.leaves.length }, (_, index) => index);
  const root = (index) => {
    while (parent[index] !== index) index = parent[index] = parent[parent[index]];
    return index;
  };
  const link = (oldLine, newLine) => {
    const [a, b] = [oldSide.leafAt[oldLine], newSide.leafAt[newLine]];
    if (a !== -1 && b !== -1) parent[root(a)] = root(count + b);
  };
  for (const line of lines) if (line.kind === ' ') link(line.oldLine, line.newLine);
  // as the line diff pairs them: a change block's k-th removed line with its k-th added line
  for (let at = 0; paired && at < lines.length; ) {
    if (lines[at].kind !== '-') {
      at++;
      continue;
    }
    const removed = at;
    while (at < lines.length && lines[at].kind === '-') at++;
    const added = at;
    while (at < lines.length && lines[at].kind === '+') at++;
    for (let k = 0; k < Math.min(added - removed, at - added); k++) link(lines[removed + k].oldLine, lines[added + k].newLine);
  }
  const byRoot = new Map();
  const sides = [
    ['old', oldSide.leaves, 0],
    ['new', newSide.leaves, count],
  ];
  for (const [side, leaves, offset] of sides) {
    leaves.forEach((entry, index) => {
      const key = root(offset + index);
      if (!byRoot.has(key)) byRoot.set(key, { old: [], new: [], first: entry.rows[0] });
      const group = byRoot.get(key);
      group[side].push(entry);
      group.first = Math.min(group.first, entry.rows[0]);
    });
  }
  const groups = [...byRoot.values()].filter((group) => group.old.length > 0 && group.new.length > 0).sort((a, b) => a.first - b.first);
  groups.forEach((group, index) => [...group.old, ...group.new].forEach((entry) => (entry.group = index)));
  const gaps = Array.from({ length: groups.length + 1 }, () => ({ old: [], new: [] }));
  for (const [side, leaves] of sides) {
    let gap = 0;
    for (const entry of leaves) {
      if (entry.group === -1) gaps[gap][side].push(entry);
      else gap = entry.group + 1;
    }
  }
  return { groups, gaps };
}

// pairs the k-th old leaf with the k-th new one, then lists the pairs, the removed leaves and the added ones
function merged(oldLeaves, newLeaves, between, how) {
  const pairs = [];
  const removed = [];
  const added = [];
  for (let k = 0; k < Math.max(oldLeaves.length, newLeaves.length); k++) {
    const [a, b] = [oldLeaves[k], newLeaves[k]];
    if (a !== undefined && b !== undefined && pairable(a, b, between)) {
      pairs.push(pair(a, b, how));
    } else {
      if (a !== undefined) removed.push({ kind: 'removed', block: a.leaf, rows: a.rows });
      if (b !== undefined) added.push({ kind: 'added', block: b.leaf, rows: b.rows });
    }
  }
  return [...pairs, ...removed, ...added];
}

function pairable(a, b, between) {
  if ((a.leaf.type === 'row') !== (b.leaf.type === 'row')) return false;
  if (a.leaf.type === 'row' && a.leaf.cells.length !== b.leaf.cells.length) return false;
  const [oldText, newText] = [plainText(a.leaf), plainText(b.leaf)];
  if (oldText.length > MAX_PAIR_LENGTH || newText.length > MAX_PAIR_LENGTH) return false;
  return !between || (a.leaf.type === b.leaf.type && diffTokens(oldText, newText).similarity >= MIN_SIMILARITY);
}

function pair(a, b, { compare, byKey }) {
  const rows = [...new Set([...a.rows, ...b.rows])].sort((x, y) => x - y);
  if (byKey ? leafKey(a.leaf) === leafKey(b.leaf) : sameLines(a.source, b.source)) return { kind: 'unchanged', block: b.leaf, rows };
  const rowsCompared = a.leaf.type === 'row';
  const formatting = !byKey && plainText(a.leaf) === plainText(b.leaf) && normalized(a.source) !== normalized(b.source);
  return {
    kind: 'changed',
    old: a.leaf,
    new: b.leaf,
    segments: rowsCompared ? null : compare(runsOf(a.leaf), runsOf(b.leaf)),
    cells: rowsCompared ? a.leaf.cells.map((cell, index) => compare(cell, b.leaf.cells[index])) : null,
    formatting,
    rows,
  };
}

// the word diff of two runs' text with whitespace runs as single spaces, each segment cut from its side's runs; whitespace-only differences are equal
function segments(oldRuns, newRuns) {
  const [oldText, newText] = [collapsed(joined(oldRuns)), collapsed(joined(newRuns))];
  if (oldText.text === newText.text) return newRuns.length === 0 ? [] : [{ op: 'equal', runs: [...newRuns] }];
  const edits = editSegments(oldText.text, newText.text);
  const lastOld = edits.findLast((edit) => edit.old !== undefined);
  const lastNew = edits.findLast((edit) => edit.new !== undefined);
  const result = [];
  for (const edit of edits) {
    const [runs, side, range] = edit.new === undefined ? [oldRuns, oldText, edit.old] : [newRuns, newText, edit.new];
    const blank = WHITESPACE.test(side.text.slice(...range));
    if (edit.op === 'delete' && blank) continue;
    const op = edit.op === 'insert' && blank ? 'equal' : edit.op;
    const cutRuns = cut(runs, range.map((offset) => side.offsets[offset]), edit === (side === oldText ? lastOld : lastNew));
    const last = result.at(-1);
    if (last?.op === op) last.runs.push(...cutRuns);
    else result.push({ op, runs: cutRuns });
  }
  return result;
}

// segments in which each picture is one word: its name stands as one code point while the words are compared, so a renamed picture is deleted
// and inserted whole
function pictureSegments(oldRuns, newRuns) {
  const tokens = new Map();
  const names = new Map();
  const tokenized = (run) => {
    if (run.image === undefined) return run;
    if (!tokens.has(run.text)) {
      const token = String.fromCodePoint(PICTURE_TOKEN + tokens.size);
      tokens.set(run.text, token);
      names.set(token, run.text);
    }
    return { ...run, text: tokens.get(run.text) };
  };
  const named = (run) => (run.image === undefined ? run : { ...run, text: names.get(run.text) });
  return segments(oldRuns.map(tokenized), newRuns.map(tokenized)).map(({ op, runs }) => ({ op, runs: runs.map(named) }));
}

// text with each whitespace run as one space, and each of its offsets' offset in the original
function collapsed(original) {
  let text = '';
  const offsets = [];
  for (const match of original.matchAll(/\s+|\S+/g)) {
    offsets.push(match.index);
    if (/\s/.test(match[0][0])) {
      text += ' ';
    } else {
      text += match[0];
      for (let index = 1; index < match[0].length; index++) offsets.push(match.index + index);
    }
  }
  offsets.push(original.length);
  return { text, offsets };
}

// the parts of runs within a range of their joined text; an empty run belongs to the range it starts in, or to the side's last
function cut(runs, [start, end], closesSide) {
  const result = [];
  let offset = 0;
  for (const run of runs) {
    const [from, to] = [Math.max(start, offset), Math.min(end, offset + run.text.length)];
    const empty = run.text.length === 0 && offset >= start && (offset < end || (closesSide && offset === end));
    if (from < to || empty) result.push({ ...run, text: run.text.slice(from - offset, to - offset) });
    offset += run.text.length;
  }
  return result;
}

function runsOf(leaf) {
  if (leaf.runs !== undefined) return leaf.runs;
  return leaf.text === undefined ? [] : [{ text: leaf.text }];
}

function plainText(leaf) {
  return leaf.type === 'row' ? leaf.cells.map(joined).join('\t') : joined(runsOf(leaf));
}

function joined(runs) {
  return runs.map((run) => run.text).join('');
}

function sameLines(a, b) {
  return a.length === b.length && a.every((line, index) => line === b[index]);
}

function normalized(source) {
  return source.join(' ').trim().replace(/\s+/g, ' ');
}
