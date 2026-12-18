/** Decisions for comments on the Table and Spreadsheet views: what cells, a sheet or a change become, and where a table's comments go. */

import { targetPositions } from './diff-selection.js';
import { itemOfRow } from './prose-diff.js';
import { lineFields, locateComment } from './review.js';
import { gridItems, shownText } from './table-diff.js';
import { columnLetters } from './workbook.js';

/** @typedef {{ sheet: number, rows: [number, number], columns: [number, number] }} CellRect
               a table view's sheet index, then grid item indices (`gridItems` order) and merged column indices, each pair's ends inclusive */

const MAX_VALUE_CELLS = 50;
const MAX_VALUES = 1000;
const FOUND = { state: 'found' };
const CHANGED_SINCE = { state: 'changedSince' };
const RANGE = /^([A-Z]{1,3})([1-9]\d*)(?::([A-Z]{1,3})([1-9]\d*))?$/;

/** A rectangle's comment fields: sheet, range, values, side, and lines and diffLines in a CSV or TSV file; or the notice refusing it. */
export function cellFields(view, file, rect, words) {
  const sheet = view.sheets[rect.sheet];
  const { table } = sheet;
  const items = between(gridItems(table), rect.rows);
  const columns = between(table.columns, rect.columns);
  const side = ['new', 'old'].find((candidate) => items.some((item) => rowOn(item, candidate)) && columns.some((column) => column[candidate] !== null));
  if (side === undefined) return { refused: words.review.selectCells };

  const kept = items.filter((item) => rowOn(item, side));
  const range = {
    rows: bounds(kept.map((item) => rowNumber(item, side))),
    columns: bounds(columns.filter((column) => column[side] !== null).map((column) => column[side] + 1)),
  };
  const fields = sheet.name === null ? {} : { sheet: nameOn(sheet, side) };
  fields.range = rangeText(range);
  const values = cutValues(table, side, range);
  if (values !== null) fields.values = values;
  fields.side = side;
  if (sheet.name !== null) return { fields };
  const lines = lineFields(file, kept.flatMap((item) => item.rows), side);
  return { fields: lines === null ? fields : { ...fields, ...lines } };
}

/** A sheet's comment fields: its name on its side, `old` for a removed sheet, else `new`. */
export function sheetFields(view, sheet) {
  const { name, status } = view.sheets[sheet];
  return { fields: { sheet: name, side: status === 'removed' ? 'old' : 'new' } };
}

/** The changes a grid row of a sheet offers: each changed cell by its merged column, or the whole row when it was added or removed. */
export function tableChangesOf(view, sheet, at) {
  const { status, table } = view.sheets[sheet];
  if (view.status !== 'changed' || status !== 'changed' || table === null) return [];
  const item = gridItems(table)[at];
  if (item.kind === 'added' || item.kind === 'removed') return [{ row: true }];
  if (item.kind !== 'changed') return [];
  return item.cells.flatMap((cell, column) => (cell.status === 'changed' ? [{ column }] : []));
}

/** A table change's draft: its fields and text, for 'undo' or 'keep'; or the notice refusing it. */
export function tableChangeDraft(view, file, { sheet, at, change }, action, words) {
  const columns = change.row ? [0, view.sheets[sheet].table.columns.length - 1] : [change.column, change.column];
  const result = cellFields(view, file, { sheet, rows: [at, at], columns }, words);
  if (result.refused !== undefined) return result;
  return { fields: result.fields, text: action === 'undo' ? words.review.undoChange : words.review.keepChange };
}

/** A table view's comments, the editor's among them: at the top, under a grid item or a sheet's heading, and the cells each highlights. */
export function placeTableComments(view, file, comments, rows) {
  const result = { top: [], under: new Map(), headings: new Map(), highlights: [] };
  const add = (map, key, entry) => map.set(key, [...(map.get(key) ?? []), entry]);
  const putUnder = (sheet, at, entry) => {
    if (!result.under.has(sheet)) result.under.set(sheet, new Map());
    add(result.under.get(sheet), at, entry);
  };
  const csv = view.sheets.length === 1 && view.sheets[0].name === null;
  const csvItems = csv ? gridItems(view.sheets[0].table) : [];

  for (const comment of comments) {
    if (comment.range == null && comment.sheet != null) {
      const sheet = sheetNamed(view, comment.sheet, comment.side);
      if (sheet === -1) result.top.push({ comment, located: CHANGED_SINCE });
      else add(result.headings, sheet, { comment, located: FOUND });
      continue;
    }
    if (comment.range == null || comment.diffLines != null) {
      // file and line comments, and a CSV range with its lines, are located by their lines
      const located = rows ? locateComment(file, comment) : { state: 'unknown' };
      if (located.state !== 'inPlace' && located.state !== 'moved') {
        result.top.push({ comment, located });
        continue;
      }
      const holding = [...new Set(targetPositions(file, located.lines).positions.map(({ index }) => itemOfRow(csvItems, index)))];
      putUnder(0, holding.at(-1), { comment, located });
      if (comment.range != null) {
        const { columns } = parseRange(comment.range);
        const shown = columnsWithin(view.sheets[0].table, comment.side, columns);
        result.highlights.push({ key: comment.key, sheet: 0, items: holding.sort((a, b) => a - b), columns: shown });
      }
      continue;
    }
    const found = rangeAt(view, csv, comment);
    if (found === null) {
      result.top.push({ comment, located: CHANGED_SINCE });
      continue;
    }
    putUnder(found.sheet, found.items.at(-1), { comment, located: FOUND });
    result.highlights.push({ key: comment.key, ...found });
  }
  return result;
}

// rule 4 of placement: a range without lines by its sheet, rows and columns on its side, and its values when it has them
function rangeAt(view, csv, comment) {
  const { side } = comment;
  const sheet = comment.sheet == null ? (csv ? 0 : -1) : sheetNamed(view, comment.sheet, side);
  const table = view.sheets[sheet]?.table ?? null;
  if (table === null) return null;
  const range = parseRange(comment.range);
  const items = [];
  gridItems(table).forEach((item, at) => {
    if (rowOn(item, side) && within(rowNumber(item, side), range.rows)) items.push(at);
  });
  const columns = columnsWithin(table, side, range.columns);
  if (items.length === 0 || columns.length === 0) return null;
  if (comment.values != null && !sameValues(rangeValues(table, side, range), comment.values)) return null;
  return { sheet, items, columns };
}

function sheetNamed(view, name, side) {
  return view.sheets.findIndex((sheet) => sheet.name !== null && nameOn(sheet, side) === name);
}

// a sheet's name on a side, null when the sheet isn't on it
function nameOn(sheet, side) {
  if (side === 'old') return sheet.status === 'added' ? null : sheet.oldName ?? sheet.name;
  return sheet.status === 'removed' ? null : sheet.name;
}

function rowOn(item, side) {
  return item.kind !== (side === 'old' ? 'added' : 'removed');
}

function rowNumber(item, side) {
  return side === 'old' ? item.oldNumber : item.number;
}

function columnsWithin(table, side, [first, last]) {
  return table.columns.flatMap((column, at) => (column[side] !== null && within(column[side] + 1, [first, last]) ? [at] : []));
}

// the range's cells on a side, row by row, as the grid shows them; null over 50 cells or 1,000 code units
function cutValues(table, side, range) {
  if (size(range.rows) * size(range.columns) > MAX_VALUE_CELLS) return null;
  const values = rangeValues(table, side, range);
  const length = values.flat().reduce((total, text) => total + text.length, 0);
  return length > MAX_VALUES ? null : values;
}

function rangeValues(table, side, { rows, columns }) {
  const byRow = new Map(gridItems(table).filter((item) => rowOn(item, side)).map((item) => [rowNumber(item, side), item]));
  const byColumn = new Map(table.columns.flatMap((column, at) => (column[side] === null ? [] : [[column[side] + 1, at]])));
  return numbers(rows).map((row) => numbers(columns).map((column) => {
    const [item, at] = [byRow.get(row), byColumn.get(column)];
    if (item === undefined || at === undefined) return '';
    const cell = item.cells[at];
    return shownText(side === 'old' && cell.status === 'changed' ? cell.old : cell.text).text;
  }));
}

function sameValues(a, b) {
  return a.length === b.length && a.every((row, at) => row.length === b[at].length && row.every((text, column) => text === b[at][column]));
}

function rangeText({ rows, columns }) {
  const first = `${columnLetters(columns[0])}${rows[0]}`;
  return rows[0] === rows[1] && columns[0] === columns[1] ? first : `${first}:${columnLetters(columns[1])}${rows[1]}`;
}

function parseRange(text) {
  const match = RANGE.exec(text);
  if (match === null) throw new Error(`Malformed range "${text}": expected A1 notation such as B4 or B4:C6.`);
  const [, firstColumn, firstRow, lastColumn = firstColumn, lastRow = firstRow] = match;
  return { rows: [Number(firstRow), Number(lastRow)], columns: [columnNumber(firstColumn), columnNumber(lastColumn)] };
}

function columnNumber(letters) {
  return [...letters].reduce((number, letter) => number * 26 + letter.charCodeAt(0) - 64, 0);
}

function between(list, [a, b]) {
  return list.slice(Math.min(a, b), Math.max(a, b) + 1);
}

function bounds(values) {
  return values.reduce(([first, last], value) => [Math.min(first, value), Math.max(last, value)], [Infinity, -Infinity]);
}

function within(value, [first, last]) {
  return value >= first && value <= last;
}

function size([first, last]) {
  return last - first + 1;
}

function numbers([first, last]) {
  return Array.from({ length: size([first, last]) }, (_, offset) => first + offset);
}
