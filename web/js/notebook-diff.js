/** Merges a notebook's old and new cells from its whole-file patch, with each changed cell's source and output changes, and folds. */

import { NotebookError, outputKey, parseNotebook } from './notebook.js';
import { foldItems, proseDiff, wholeSides } from './prose-diff.js';
import { textPatch } from './text-patch.js';
import { diffTokens, editScript, editSegments, MIN_SIMILARITY } from './word-diff.js';
import { fill } from './words.js';

/** @typedef {import('./notebook.js').Cell} Cell */
/** @typedef {import('./notebook.js').Output} Output */
/** @typedef {{ op: 'equal'|'delete'|'insert', old?: [number, number], new?: [number, number] }} Segment */
/** @typedef {{ kind: 'prose', prose: ReturnType<typeof proseDiff> } | { kind: 'lines', file: object }} SourceDiff */
/** @typedef {{ kind: 'unchanged'|'removed'|'added', output: Output }
             | { kind: 'changed', old: Output, new: Output, segments: Segment[]|null }} OutputItem   segments of text, or of an error's traceback */
/** @typedef {{ kind: 'unchanged', cell: Cell, outputs: OutputItem[], rows: number[] }
             | { kind: 'changed', old: Cell, new: Cell, source: SourceDiff|null, outputs: OutputItem[], rows: number[] }
             | { kind: 'removed'|'added', cell: Cell, rows: number[] }
             | { kind: 'fold', items: NotebookItem[] }} NotebookItem */
/** @typedef {{ cellsChanged: number, cellsAdded: number, cellsRemoved: number, outputsChanged: number }} NotebookCounts */

const MAX_PAIR_LENGTH = 20_000;
const COUNTS = ['cellsChanged', 'cellsAdded', 'cellsRemoved', 'outputsChanged'];

/** A notebook's cells from its patch: `{ whole: true, status, metadataOnly, language, items, counts }`, `{ whole: true, error }` or `{ whole: false }`. */
export function notebookDiff(file) {
  const sides = wholeSides(file);
  if (sides === null) return { whole: false };
  const notebooks = { old: null, new: null };
  for (const side of ['old', 'new']) {
    if ((side === 'old' ? file.oldPath : file.newPath) === null) continue;
    try {
      notebooks[side] = parseNotebook(sides[side].text);
    } catch (error) {
      if (!(error instanceof NotebookError)) throw error;
      return { whole: true, error: { side, reason: error.reason, line: error.line, field: error.field } };
    }
  }
  const [oldCells, newCells] = [notebooks.old?.cells ?? [], notebooks.new?.cells ?? []];
  const rowsOf = (side, cell) => sides[side].rows.slice(cell.lines[0] - 1, cell.lines[1]);
  const counts = { cellsChanged: 0, cellsAdded: 0, cellsRemoved: 0, outputsChanged: 0 };
  const items = sequence(oldCells, newCells).map(([oldIndex, newIndex]) => {
    if (newIndex === null) {
      counts.cellsRemoved++;
      return { kind: 'removed', cell: oldCells[oldIndex], rows: rowsOf('old', oldCells[oldIndex]) };
    }
    if (oldIndex === null) {
      counts.cellsAdded++;
      return { kind: 'added', cell: newCells[newIndex], rows: rowsOf('new', newCells[newIndex]) };
    }
    const [a, b] = [oldCells[oldIndex], newCells[newIndex]];
    return pairItem(a, b, joinedRows(rowsOf('old', a), rowsOf('new', b)), counts);
  });
  const status = file.oldPath === null ? 'added' : file.newPath === null ? 'removed' : 'changed';
  const metadataOnly = status === 'changed' && items.every((item) => item.kind === 'unchanged') && sides.old.text !== sides.new.text;
  const language = notebooks.new?.language ?? notebooks.old?.language ?? null;
  return { whole: true, status, metadataOnly, language, items, counts };
}

/** Folds a notebook's items as `foldItems` folds prose, keeping open each cell that shows one of the rows in `keep`. */
export function foldCells(items, keep = []) {
  return foldItems(items, keep);
}

/** The counts line in the window's words, such as "2 cells changed, 1 cell added, 1 output changed"; '' when nothing changed. */
export function countsText(counts, words) {
  return COUNTS.filter((name) => counts[name] > 0)
    .map((name) => fill(words.notebooks[name], { count: counts[name] }))
    .join(', ');
}

// rules 2 and 6: each shown cell as [old index, new index], null on the side it lacks
function sequence(oldCells, newCells) {
  const oldOf = byId(oldCells, newCells);
  return oldOf === null ? byOrder(oldCells, newCells) : merged(oldCells.length, oldOf);
}

// each new cell's partner by its id, -1 for none or a cell whose type changed; null unless every cell has an id, unique on its side
function byId(oldCells, newCells) {
  const unique = (cells) => cells.every((cell) => cell.id !== null) && new Set(cells.map((cell) => cell.id)).size === cells.length;
  if (!unique(oldCells) || !unique(newCells)) return null;
  const byKey = new Map(oldCells.map((cell, index) => [cell.id, index]));
  return newCells.map((cell) => {
    const match = byKey.get(cell.id);
    return match !== undefined && oldCells[match].type === cell.type ? match : -1;
  });
}

// pairs and added cells in the new order, each removed cell after the cell paired with its nearest paired old predecessor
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

// equal cells kept by the shortest edit script of their types and sources; between them pairs by words, then removed, then added cells
function byOrder(oldCells, newCells) {
  const ids = new Map();
  const keys = (cells) => cells.map((cell) => {
    const key = `${cell.type}\n${cell.source}`;
    if (!ids.has(key)) ids.set(key, ids.size);
    return ids.get(key);
  });
  const script = editScript(keys(oldCells), keys(newCells));
  const result = [];
  const gap = (removed, added) => {
    const [pairs, rest, extra] = [[], [], []];
    for (let k = 0; k < Math.max(removed.length, added.length); k++) {
      const [a, b] = [removed[k], added[k]];
      if (a !== undefined && b !== undefined && alike(oldCells[a], newCells[b])) {
        pairs.push([a, b]);
      } else {
        if (a !== undefined) rest.push([a, null]);
        if (b !== undefined) extra.push([null, b]);
      }
    }
    result.push(...pairs, ...rest, ...extra);
  };
  let [oldIndex, newIndex, removed, added] = [0, 0, [], []];
  while (oldIndex < oldCells.length || newIndex < newCells.length) {
    if (oldIndex < oldCells.length && script.removed[oldIndex]) {
      removed.push(oldIndex++);
    } else if (newIndex < newCells.length && script.added[newIndex]) {
      added.push(newIndex++);
    } else {
      gap(removed, added);
      [removed, added] = [[], []];
      result.push([oldIndex++, newIndex++]);
    }
  }
  gap(removed, added);
  return result;
}

function alike(a, b) {
  if (a.type !== b.type || a.source.length > MAX_PAIR_LENGTH || b.source.length > MAX_PAIR_LENGTH) return false;
  return diffTokens(a.source, b.source).similarity >= MIN_SIMILARITY;
}

// rule 3: unchanged when the sources and outputs are equal; rules 4 and 5 for a changed pair's source and outputs
function pairItem(a, b, rows, counts) {
  const outputs = outputItems(a.outputs, b.outputs);
  const changedOutputs = outputs.filter((output) => output.kind !== 'unchanged').length;
  if (a.source === b.source && changedOutputs === 0) return { kind: 'unchanged', cell: b, outputs, rows };
  counts.cellsChanged++;
  counts.outputsChanged += changedOutputs;
  let source = null;
  if (a.source !== b.source) {
    const file = textPatch(a.source, b.source);
    source = b.type === 'markdown' ? { kind: 'prose', prose: proseDiff(file, 'markdown') } : { kind: 'lines', file };
  }
  return { kind: 'changed', old: a, new: b, source, outputs, rows };
}

// rule 5: equal outputs kept by the shortest edit script; between them pairs of one kind in order, then removed, then added outputs
function outputItems(oldOutputs, newOutputs) {
  const ids = new Map();
  const keys = (outputs) => outputs.map((output) => {
    const key = outputKey(output);
    if (!ids.has(key)) ids.set(key, ids.size);
    return ids.get(key);
  });
  const script = editScript(keys(oldOutputs), keys(newOutputs));
  const result = [];
  const gap = (removed, added) => {
    const partner = new Map();
    let last = -1;
    for (const output of removed) {
      const match = added.findIndex((candidate, index) => index > last && candidate.kind === output.kind);
      if (match === -1) continue;
      partner.set(output, added[match]);
      last = match;
    }
    const paired = new Set(partner.values());
    for (const [before, after] of partner) result.push({ kind: 'changed', old: before, new: after, segments: segmentsOf(before, after) });
    for (const output of removed) if (!partner.has(output)) result.push({ kind: 'removed', output });
    for (const output of added) if (!paired.has(output)) result.push({ kind: 'added', output });
  };
  let [oldIndex, newIndex, removed, added] = [0, 0, [], []];
  while (oldIndex < oldOutputs.length || newIndex < newOutputs.length) {
    if (oldIndex < oldOutputs.length && script.removed[oldIndex]) {
      removed.push(oldOutputs[oldIndex++]);
    } else if (newIndex < newOutputs.length && script.added[newIndex]) {
      added.push(newOutputs[newIndex++]);
    } else {
      gap(removed, added);
      [removed, added] = [[], []];
      oldIndex++;
      result.push({ kind: 'unchanged', output: newOutputs[newIndex++] });
    }
  }
  gap(removed, added);
  return result;
}

// the word changes of two outputs' text, or of two errors' tracebacks; null for images, unshown outputs and texts over 20,000 characters
function segmentsOf(a, b) {
  const field = a.kind === 'error' ? 'traceback' : 'text';
  const [before, after] = [a[field], b[field]];
  if (typeof before !== 'string' || before.length > MAX_PAIR_LENGTH || after.length > MAX_PAIR_LENGTH) return null;
  return editSegments(before, after);
}

function joinedRows(a, b) {
  if (a.length === b.length && a.every((row, index) => row === b[index])) return a;
  return [...new Set([...a, ...b])].sort((x, y) => x - y);
}
