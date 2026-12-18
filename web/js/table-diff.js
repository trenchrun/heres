/** Merges two tables into columns and rows with their changes and folds: CSV and TSV files from their whole-file patch, and workbooks sheet by sheet. */

import { csvDelimiter, CsvError, parseCsv } from './csv.js';
import { foldItems, wholeSides } from './prose-diff.js';
import { editScript } from './word-diff.js';
import { columnLetters } from './workbook.js';
import { fill } from './words.js';

/** @typedef {{ letter: string, status: 'paired'|'removed'|'added', old: number|null, new: number|null }} Column   indices into each side's cells */
/** @typedef {{ text: string, status: 'same'|'changed'|'removed'|'added', old?: string, formula?: { old: string|null, new: string|null } }} Cell */
/** @typedef {{ kind: 'unchanged'|'changed'|'removed'|'added', number: number, oldNumber: number|null, cells: Cell[], rows: number[] }
             | { kind: 'fold', items: TableItem[] }} TableItem   cells by the merged columns; `number` on the new side, the old for removed rows */
/** @typedef {{ cells: number, rowsAdded: number, rowsRemoved: number, columnsAdded: number, columnsRemoved: number }} Counts */
/** @typedef {{ columns: Column[], header: TableItem|null, items: TableItem[], counts: Counts }} TableDiff */
/** @typedef {{ name: string, oldName: string|null, status: 'unchanged'|'changed'|'renamed'|'added'|'removed', shown: boolean,
               table: TableDiff|null }} SheetDiff   `oldName` when renamed */

const MAX_EDITS = 2000;
const LOOK_AHEAD = 50;
const MAX_SHOWN = 200;
const COUNTS = ['cells', 'rowsAdded', 'rowsRemoved', 'columnsAdded', 'columnsRemoved'];

/** Merges two tables' rows, each `{ number, cells, formulas?, rows? }`; `rows` are hunk rows, which items carry for placement. */
export function tableDiff(oldRows, newRows) {
  const [oldHeaded, newHeaded] = [hasHeader(oldRows), hasHeader(newRows)];
  const headed = oldHeaded && newHeaded;
  const [oldWidth, newWidth] = [widthOf(oldRows), widthOf(newRows)];
  const columns = headed ? columnsByHeader(oldRows[0].cells, newRows[0].cells, oldWidth, newWidth) : columnsByPosition(oldWidth, newWidth);
  const counts = {
    cells: 0,
    rowsAdded: 0,
    rowsRemoved: 0,
    columnsAdded: columns.filter((column) => column.status === 'added').length,
    columnsRemoved: columns.filter((column) => column.status === 'removed').length,
  };
  const build = items(columns, counts);

  // a side without rows takes the other side's header, as an added or deleted file's
  let header = null;
  let [oldBody, newBody] = [oldRows, newRows];
  if (headed) header = build.pair(oldRows[0], newRows[0]);
  else if (oldRows.length === 0 && newHeaded) header = build.one('added', newRows[0], false);
  else if (newRows.length === 0 && oldHeaded) header = build.one('removed', oldRows[0], false);
  if (header !== null) [oldBody, newBody] = [oldRows.slice(1), newRows.slice(1)];

  const partner = partners(oldBody, newBody, columns.filter((column) => column.status === 'paired'));
  const paired = new Uint8Array(oldBody.length);
  for (const index of partner) if (index !== -1) paired[index] = 1;
  const rows = [];
  let next = 0;
  const removedBefore = (limit) => {
    for (; next < limit; next++) if (!paired[next]) rows.push(build.one('removed', oldBody[next]));
  };
  newBody.forEach((row, index) => {
    const match = partner[index];
    if (match === -1) {
      rows.push(build.one('added', row));
    } else {
      removedBefore(match);
      rows.push(build.pair(oldBody[match], row));
      next = match + 1;
    }
  });
  removedBefore(oldBody.length);
  return { columns, header, items: rows, counts };
}

/** A CSV or TSV file's table from its patch: `{ whole: true, status, table }`, `{ whole: true, error: { side, reason, line } }` or `{ whole: false }`. */
export function csvDiff(file, path) {
  const sides = wholeSides(file);
  if (sides === null) return { whole: false };
  const rows = {};
  for (const side of ['old', 'new']) {
    const { text, rows: hunkRows } = sides[side];
    try {
      rows[side] = parseCsv(text, csvDelimiter(path, text)).map((record) => ({
        number: record.number,
        cells: record.cells,
        rows: hunkRows.slice(record.lines[0] - 1, record.lines[1]),
      }));
    } catch (error) {
      if (!(error instanceof CsvError)) throw error;
      return { whole: true, error: { side, reason: error.reason, line: error.line } };
    }
  }
  const table = tableDiff(rows.old, rows.new);
  const all = gridItems(table);
  const every = (kind) => all.length > 0 && all.every((item) => item.kind === kind);
  return { whole: true, status: every('added') ? 'added' : every('removed') ? 'removed' : 'changed', table };
}

/** Two workbooks' sheets merged, either null for an added or removed file: `{ status, sheets: SheetDiff[] }`. */
export function workbookDiff(oldBook, newBook) {
  const [oldSheets, newSheets] = [oldBook?.sheets ?? [], newBook?.sheets ?? []];
  const newOf = new Array(oldSheets.length).fill(-1);
  const oldOf = new Array(newSheets.length).fill(-1);
  for (const field of ['name', 'sheetId']) {
    const unpaired = new Map();
    oldSheets.forEach((sheet, index) => {
      if (newOf[index] === -1) unpaired.set(sheet[field], index);
    });
    newSheets.forEach((sheet, index) => {
      const match = oldOf[index] === -1 ? unpaired.get(sheet[field]) : undefined;
      if (match === undefined || newOf[match] !== -1) return;
      newOf[match] = index;
      oldOf[index] = match;
    });
  }
  const sheets = merged(newOf, oldOf).map(([oldIndex, newIndex]) => sheetDiff(oldSheets[oldIndex ?? -1], newSheets[newIndex ?? -1]));
  return { status: oldBook === null ? 'added' : newBook === null ? 'removed' : 'changed', sheets };
}

/** A table's rows in the grid's order, its header first: the items a table view's cards and highlights name by index. */
export function gridItems(table) {
  return table.header === null ? table.items : [table.header, ...table.items];
}

/** Folds a table's items as `foldItems` folds prose, keeping open each row that shows one of the rows in `keep` or is in `held`. */
export function foldRows(items, keep = [], held = new Set()) {
  return foldItems(items, keep, held);
}

/** The counts line in the window's words, such as "12 cells changed, 3 rows added"; '' when nothing changed. */
export function countsText(counts, words) {
  return COUNTS.filter((name) => counts[name] > 0)
    .map((name) => fill(words.tables[name], { count: counts[name] }))
    .join(', ');
}

/** A cell's text as the grid shows it: whitespace runs as one space, cut at 200 characters with "…"; `full` when it was cut. */
export function shownText(text) {
  const joined = /\s/.test(text) ? text.replace(/\s+/g, ' ') : text;
  if (joined.length <= MAX_SHOWN) return { text: joined, full: null };
  const characters = [...joined];
  if (characters.length <= MAX_SHOWN) return { text: joined, full: null };
  return { text: `${characters.slice(0, MAX_SHOWN - 1).join('')}…`, full: text };
}

// rule 1: a first row with a cell, every cell non-empty, the cells distinct, and one not a number
function hasHeader(rows) {
  const cells = rows[0]?.cells ?? [];
  if (cells.length === 0 || cells.some((cell) => cell.trim() === '') || new Set(cells).size < cells.length) return false;
  return cells.some((cell) => !Number.isFinite(Number(cell)));
}

function widthOf(rows) {
  let width = 0;
  for (const row of rows) width = Math.max(width, row.cells.length);
  return width;
}

// rule 2: same header text, then the k-th unpaired old and new column after the same paired column
function columnsByHeader(oldNames, newNames, oldWidth, newWidth) {
  const newOf = new Array(oldWidth).fill(-1);
  const oldOf = new Array(newWidth).fill(-1);
  const byName = new Map(newNames.map((name, index) => [name, index]));
  oldNames.forEach((name, index) => {
    const match = byName.get(name);
    if (match === undefined) return;
    newOf[index] = match;
    oldOf[match] = index;
  });
  // unpaired columns grouped by the new index of the paired column before them, -1 at the table's start
  const groups = new Map();
  const group = (key) => {
    if (!groups.has(key)) groups.set(key, { old: [], new: [] });
    return groups.get(key);
  };
  let key = -1;
  newOf.forEach((match, index) => {
    if (match === -1) group(key).old.push(index);
    else key = match;
  });
  key = -1;
  oldOf.forEach((match, index) => {
    if (match === -1) group(key).new.push(index);
    else key = index;
  });
  for (const { old, new: added } of groups.values()) {
    for (let k = 0; k < Math.min(old.length, added.length); k++) {
      newOf[old[k]] = added[k];
      oldOf[added[k]] = old[k];
    }
  }
  return columnsOf(newOf, oldOf);
}

function columnsByPosition(oldWidth, newWidth) {
  const newOf = Array.from({ length: oldWidth }, (_, index) => (index < newWidth ? index : -1));
  const oldOf = Array.from({ length: newWidth }, (_, index) => (index < oldWidth ? index : -1));
  return columnsOf(newOf, oldOf);
}

function columnsOf(newOf, oldOf) {
  return merged(newOf, oldOf).map(([oldIndex, newIndex]) => {
    if (newIndex === null) return { letter: columnLetters(oldIndex + 1), status: 'removed', old: oldIndex, new: null };
    return { letter: columnLetters(newIndex + 1), status: oldIndex === null ? 'added' : 'paired', old: oldIndex, new: newIndex };
  });
}

// rule 3's order, for columns and sheets: the new side's, each removed one after the one paired with its nearest paired old predecessor
function merged(newOf, oldOf) {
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

// rules 4 to 6: each new row's partner on the old side, -1 for added rows; partners rise on both sides
function partners(oldRows, newRows, columns) {
  const ids = new Map();
  const keys = (rows, side) => rows.map((row) => {
    const key = JSON.stringify(columns.map((column) => row.cells[column[side]] ?? ''));
    if (!ids.has(key)) ids.set(key, ids.size);
    return ids.get(key);
  });
  const partner = new Int32Array(newRows.length).fill(-1);
  const script = editScript(keys(oldRows, 'old'), keys(newRows, 'new'), MAX_EDITS);
  if (script === null) {
    for (let index = 0; index < Math.min(oldRows.length, newRows.length); index++) partner[index] = index;
    return partner;
  }

  const alike = (oldRow, newRow) => {
    let equal = 0;
    for (const column of columns) if ((oldRow.cells[column.old] ?? '') === (newRow.cells[column.new] ?? '')) equal++;
    return equal > 0 && 2 * equal >= columns.length;
  };
  const pairGap = (removed, added) => {
    let last = -1;
    for (const oldIndex of removed) {
      for (let k = last + 1; k < Math.min(added.length, last + 1 + LOOK_AHEAD); k++) {
        if (!alike(oldRows[oldIndex], newRows[added[k]])) continue;
        partner[added[k]] = oldIndex;
        last = k;
        break;
      }
    }
  };
  let [oldIndex, newIndex, removed, added] = [0, 0, [], []];
  while (oldIndex < oldRows.length || newIndex < newRows.length) {
    if (oldIndex < oldRows.length && script.removed[oldIndex]) {
      removed.push(oldIndex++);
    } else if (newIndex < newRows.length && script.added[newIndex]) {
      added.push(newIndex++);
    } else {
      pairGap(removed, added);
      [removed, added] = [[], []];
      partner[newIndex++] = oldIndex++;
    }
  }
  pairGap(removed, added);
  return partner;
}

function items(columns, counts) {
  const pair = (oldRow, newRow) => {
    let changed = 0;
    const cells = columns.map((column) => {
      if (column.status === 'removed') return { text: oldRow.cells[column.old] ?? '', status: 'removed' };
      if (column.status === 'added') return { text: newRow.cells[column.new] ?? '', status: 'added' };
      const [before, after] = [oldRow.cells[column.old] ?? '', newRow.cells[column.new] ?? ''];
      const [oldFormula, newFormula] = [oldRow.formulas?.[column.old] ?? null, newRow.formulas?.[column.new] ?? null];
      if (before === after && oldFormula === newFormula) return { text: after, status: 'same' };
      changed++;
      const cell = { text: after, status: 'changed', old: before };
      if (oldFormula !== newFormula) cell.formula = { old: oldFormula, new: newFormula };
      return cell;
    });
    counts.cells += changed;
    const rows = joinedRows(oldRow.rows ?? [], newRow.rows ?? []);
    return { kind: changed > 0 ? 'changed' : 'unchanged', number: newRow.number, oldNumber: oldRow.number, cells, rows };
  };
  const one = (kind, row, counted = true) => {
    const side = kind === 'added' ? 'new' : 'old';
    if (counted) counts[kind === 'added' ? 'rowsAdded' : 'rowsRemoved']++;
    const cells = columns.map((column) => ({ text: column[side] === null ? '' : row.cells[column[side]] ?? '', status: kind }));
    return { kind, number: row.number, oldNumber: kind === 'added' ? null : row.number, cells, rows: row.rows ?? [] };
  };
  return { pair, one };
}

function joinedRows(a, b) {
  if (a.length === b.length && a.every((row, index) => row === b[index])) return a;
  return [...new Set([...a, ...b])].sort((x, y) => x - y);
}

function sheetDiff(oldSheet, newSheet) {
  if (oldSheet === undefined || newSheet === undefined) {
    const [sheet, status] = oldSheet === undefined ? [newSheet, 'added'] : [oldSheet, 'removed'];
    const rows = sheet.shown ? sheetRows(sheet) : null;
    const table = rows === null ? null : status === 'added' ? tableDiff([], rows) : tableDiff(rows, []);
    return { name: sheet.name, oldName: null, status, shown: sheet.shown, table };
  }
  const renamed = oldSheet.name !== newSheet.name;
  const shown = oldSheet.shown && newSheet.shown;
  const table = shown ? tableDiff(sheetRows(oldSheet), sheetRows(newSheet)) : null;
  const changed = table === null ? oldSheet.shown !== newSheet.shown : Object.values(table.counts).some((count) => count > 0);
  const status = changed ? 'changed' : renamed ? 'renamed' : 'unchanged';
  return { name: newSheet.name, oldName: renamed ? oldSheet.name : null, status, shown, table };
}

// a sheet's rows with their cells laid out by column number, empty columns as empty strings
function sheetRows(sheet) {
  return sheet.rows.map((row) => {
    const width = Math.max(0, ...row.cells.keys());
    const cells = new Array(width).fill('');
    const formulas = new Array(width).fill(null);
    for (const [column, cell] of row.cells) {
      cells[column - 1] = cell.text;
      formulas[column - 1] = cell.formula;
    }
    return { number: row.number, cells, formulas };
  });
}
