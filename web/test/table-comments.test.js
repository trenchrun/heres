import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { csvDiff, gridItems, tableDiff, workbookDiff } from '../js/table-diff.js';
import { cellFields, placeTableComments, sheetFields, tableChangeDraft, tableChangesOf } from '../js/table-comments.js';
import { textPatch } from '../js/text-patch.js';
import { readWorkbook } from '../js/workbook.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recordedContent, recordedDiff } from './helpers.js';

const plain = WORDS.plainWords;
const git = WORDS.gitTerms;
const data = loadFixtures('data');

const rows = (...records) => records.map((cells, index) => ({ number: index + 1, cells }));
const book = (table, { name = 'Budget', oldName = null, status = 'changed' } = {}) => ({
  kind: 'table',
  status: 'changed',
  sheets: [{ name, oldName, status, shown: true, table }],
});
const rect = (rowsAt, columns, sheet = 0) => ({ sheet, rows: rowsAt, columns });
const atOf = (table, first) => gridItems(table).findIndex((item) => item.cells[0].text === first);
const lines = (count, text = (index) => String(index)) => Array.from({ length: count }, (_, index) => `${text(index)}\n`).join('');

function csv(oldText, newText, path = 'f.csv') {
  const file = textPatch(oldText, newText);
  const diff = csvDiff(file, path);
  return { file, view: { kind: 'table', status: diff.status, sheets: [{ name: null, oldName: null, status: diff.status, shown: true, table: diff.table }] } };
}

const sheet = (name, sheetId, records) => ({
  name,
  sheetId,
  shown: true,
  rows: records.map((cells, index) => ({ number: index + 1, cells: new Map(cells.map((text, column) => [column + 1, { text, formula: null }])) })),
  columns: Math.max(0, ...records.map((cells) => cells.length)),
});

function recordedCsv(subject) {
  const path = 'data/claims.csv';
  const file = findPatch(parsePatch(recordedDiff(data, subject, path, { full: true }).diff), path);
  const diff = csvDiff(file, path);
  return { file, view: { kind: 'table', status: diff.status, sheets: [{ name: null, oldName: null, status: diff.status, shown: true, table: diff.table }] } };
}

async function budget() {
  const before = await readWorkbook(recordedContent(data, 'Start the data folder', 'reports/budget.xlsx'));
  const after = await readWorkbook(recordedContent(data, 'Update the budget', 'reports/budget.xlsx'));
  return { kind: 'table', ...workbookDiff(before, after) };
}

const comment = (key, fields) => ({ key, number: null, commit: 'abc1234', file: 'f.csv', ...fields, text: 'Check this.', reply: null });
const keys = (entries) => entries.map(({ comment: { key } }) => key);
const under = (placed) => [...placed.under].map(([sheetAt, byItem]) => [sheetAt, [...byItem].map(([at, entries]) => [at, keys(entries)])]);

test('a rectangle of paired cells is on new: its sheet, range and values', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Vet', '20']), rows(['Item', 'Amount'], ['Food', '12'], ['Vet', '20']));

  assert.deepEqual(cellFields(book(table), null, rect([1, 2], [0, 1]), plain), {
    fields: { sheet: 'Budget', range: 'A2:B3', values: [['Food', '12'], ['Vet', '20']], side: 'new' },
  });
  assert.deepEqual(cellFields(book(table), null, rect([2, 2], [1, 1]), plain).fields.range, 'B3');
});

test('a rectangle\'s ends may come in either order', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Vet', '20']), rows(['Item', 'Amount'], ['Food', '12'], ['Vet', '20']));

  assert.deepEqual(cellFields(book(table), null, rect([2, 1], [1, 0]), plain), cellFields(book(table), null, rect([1, 2], [0, 1]), plain));
});

test('a rectangle of removed rows only is on old, with their old numbers and the sheet\'s old name', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Vet', '20'], ['Rent', '30']), rows(['Item', 'Amount'], ['Rent', '30']));
  const view = book(table, { name: 'Plan', oldName: 'Budget' });

  assert.deepEqual(cellFields(view, null, rect([atOf(table, 'Food'), atOf(table, 'Vet')], [0, 1]), plain), {
    fields: { sheet: 'Budget', range: 'A2:B3', values: [['Food', '10'], ['Vet', '20']], side: 'old' },
  });
  assert.equal(cellFields(view, null, rect([atOf(table, 'Rent'), atOf(table, 'Rent')], [0, 0]), plain).fields.sheet, 'Plan');
});

test('a rectangle across removed and added rows is on new, skipping the removed ones', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Rent', '30']), rows(['Item', 'Amount'], ['Toys', '90'], ['Rent', '30']));
  const items = gridItems(table).map((item) => [item.kind, item.cells[0].text]);

  assert.deepEqual(items, [['unchanged', 'Item'], ['added', 'Toys'], ['removed', 'Food'], ['unchanged', 'Rent']]);
  assert.deepEqual(cellFields(book(table), null, rect([1, 3], [0, 1]), plain).fields, {
    sheet: 'Budget', range: 'A2:B3', values: [['Toys', '90'], ['Rent', '30']], side: 'new',
  });
});

test('a rectangle with no cell on either side is refused', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Rent', '30']), rows(['Item', 'Amount', 'Note'], ['Rent', '30', 'monthly']));
  const food = atOf(table, 'Food');

  assert.deepEqual(cellFields(book(table), null, rect([food, food], [2, 2]), plain), { refused: 'Select cells to comment on them.' });
  assert.deepEqual(cellFields(book(table), null, rect([food, food], [2, 2]), git), { refused: git.review.selectCells });
});

test('removed and added columns take their letters on each side', () => {
  const table = tableDiff(rows(['Item', 'Old', 'Amount'], ['Food', 'x', '10']), rows(['Item', 'Amount', 'New'], ['Food', '10', 'y']));

  assert.deepEqual(table.columns.map((column) => [column.letter, column.status]), [['A', 'paired'], ['B', 'removed'], ['B', 'paired'], ['C', 'added']]);
  assert.deepEqual(cellFields(book(table), null, rect([1, 1], [1, 1]), plain).fields, { sheet: 'Budget', range: 'B2', values: [['x']], side: 'old' });
  assert.deepEqual(cellFields(book(table), null, rect([1, 1], [3, 3]), plain).fields, { sheet: 'Budget', range: 'C2', values: [['y']], side: 'new' });
  assert.deepEqual(cellFields(book(table), null, rect([1, 1], [0, 3]), plain).fields, {
    sheet: 'Budget', range: 'A2:C2', values: [['Food', '10', 'y']], side: 'new',
  });
});

test('a removed row\'s range over reordered columns spans the old columns between', () => {
  const table = tableDiff(rows(['A', 'B', 'C'], ['1', '2', '3'], ['4', '5', '6']), rows(['C', 'A', 'B'], ['6', '4', '5']));
  const removed = gridItems(table).findIndex((item) => item.kind === 'removed');

  assert.deepEqual(cellFields(book(table), null, rect([removed, removed], [0, 1]), plain).fields, {
    sheet: 'Budget', range: 'A2:C2', values: [['1', '2', '3']], side: 'old',
  });
});

test('values are as the grid shows them, and empty for rows the sheet lacks on the side', () => {
  const long = 'x'.repeat(250);
  const sparse = (cells) => ({ name: 'S', sheetId: '1', shown: true, columns: 2, rows: cells.map(([number, texts]) => ({
    number, cells: new Map(texts.map((text, column) => [column + 1, { text, formula: null }])),
  })) });
  const view = { kind: 'table', ...workbookDiff({ sheets: [sparse([[2, ['a  b', '1']], [5, [long, '2']]])] }, { sheets: [sparse([])] }) };

  assert.deepEqual(cellFields(view, null, rect([0, 1], [0, 1]), plain).fields, {
    sheet: 'S', range: 'A2:B5', values: [['a b', '1'], ['', ''], ['', ''], [`${'x'.repeat(199)}…`, '2']], side: 'old',
  });
});

test('values are left out over 50 cells, and over 1,000 code units together', () => {
  const tall = tableDiff([], rows(...Array.from({ length: 51 }, (_, index) => [String(index)])));
  const wide = (last) => tableDiff([], rows([...Array.from({ length: 5 }, () => 'y'.repeat(200)), last]));

  assert.equal(cellFields(book(tall), null, rect([0, 49], [0, 0]), plain).fields.values.length, 50);
  assert.deepEqual(cellFields(book(tall), null, rect([0, 50], [0, 0]), plain).fields, { sheet: 'Budget', range: 'A1:A51', side: 'new' });
  assert.equal(cellFields(book(wide('')), null, rect([0, 0], [0, 5]), plain).fields.values[0].length, 6);
  assert.equal(cellFields(book(wide('z')), null, rect([0, 0], [0, 5]), plain).fields.values, undefined);
});

test('a CSV file\'s cells carry no sheet, and the lines of their rows\' records', () => {
  const { file, view } = csv('Item,Amount\nFood,10\nVet,20\n', 'Item,Amount\nFood,10\nVet,25\n');

  assert.deepEqual(cellFields(view, file, rect([2, 2], [1, 1]), plain), {
    fields: {
      range: 'B3',
      values: [['25']],
      side: 'new',
      lines: { side: 'new', start: 3, end: 3 },
      diffLines: [{ kind: '-', old: 3, new: null, text: 'Vet,20' }, { kind: '+', old: null, new: 3, text: 'Vet,25' }],
    },
  });
});

test('a CSV rectangle over more than 400 lines carries no lines', () => {
  const { file, view } = csv('', `Item,Amount\n${lines(400, (index) => `i${index},${index}`)}`);

  assert.deepEqual(cellFields(view, file, rect([0, 399], [0, 0]), plain).fields.lines, { side: 'new', start: 1, end: 400 });
  assert.deepEqual(cellFields(view, file, rect([0, 400], [0, 0]), plain).fields, { range: 'A1:A401', side: 'new' });
});

test('a sheet\'s fields: an added or renamed sheet on new by its name, a removed one on old', () => {
  const view = {
    kind: 'table',
    ...workbookDiff(
      { sheets: [sheet('Notes', '1', [['a']]), sheet('Gone', '2', [['b']])] },
      { sheets: [sheet('Assumptions', '1', [['a']]), sheet('Q3', '3', [['c']])] },
    ),
  };

  assert.deepEqual(view.sheets.map((entry) => [entry.name, entry.status]), [['Assumptions', 'renamed'], ['Gone', 'removed'], ['Q3', 'added']]);
  assert.deepEqual(view.sheets.map((_, at) => sheetFields(view, at)), [
    { fields: { sheet: 'Assumptions', side: 'new' } },
    { fields: { sheet: 'Gone', side: 'old' } },
    { fields: { sheet: 'Q3', side: 'new' } },
  ]);
});

test('a changed table offers each changed cell by its column, and added and removed rows whole', () => {
  const table = tableDiff(
    rows(['Item', 'Amount', 'Due', 'Paid'], ['Food', '10', 'May', 'no'], ['Vet', '20', 'June', 'no'], ['Rent', '30', 'July', 'yes']),
    rows(['Item', 'Amount', 'Due', 'Paid'], ['Food', '12', 'April', 'no'], ['Rent', '30', 'July', 'yes'], ['Toys', '90', 'May', 'no']),
  );
  const view = book(table);

  assert.deepEqual(gridItems(table).map((_, at) => tableChangesOf(view, 0, at)), [[], [{ column: 1 }, { column: 2 }], [{ row: true }], [], [{ row: true }]]);
});

test('an added file, and unchanged, renamed-only and added sheets, offer no changes', () => {
  const added = csv('', 'Item,Amount\nFood,10\n');
  const view = {
    kind: 'table',
    ...workbookDiff(
      { sheets: [sheet('Notes', '1', [['a']]), sheet('Plan', '2', [['b']])] },
      { sheets: [sheet('Assumptions', '1', [['a']]), sheet('Plan', '2', [['b']]), sheet('Q3', '3', [['c']])] },
    ),
  };

  assert.deepEqual(tableChangesOf(added.view, 0, 1), []);
  assert.deepEqual(view.sheets.map((entry) => entry.status), ['renamed', 'unchanged', 'added']);
  assert.deepEqual(view.sheets.map((_, at) => tableChangesOf(view, at, 0)), [[], [], []]);
});

test('a change\'s draft: a changed cell on new, an added row on new and a removed row on old, each across its columns', () => {
  const { file, view } = csv('Item,Amount\nFood,10\nVet,20\n', 'Item,Amount\nFood,12\nToys,90\n');
  const items = gridItems(view.sheets[0].table).map((item) => [item.kind, item.cells[0].text]);

  assert.deepEqual(items, [['unchanged', 'Item'], ['changed', 'Food'], ['added', 'Toys'], ['removed', 'Vet']]);
  assert.deepEqual(tableChangeDraft(view, file, { sheet: 0, at: 1, change: { column: 1 } }, 'undo', plain), {
    fields: {
      range: 'B2',
      values: [['12']],
      side: 'new',
      lines: { side: 'new', start: 2, end: 2 },
      diffLines: [{ kind: '-', old: 2, new: null, text: 'Food,10' }, { kind: '+', old: null, new: 2, text: 'Food,12' }],
    },
    text: 'Undo this change.',
  });
  assert.deepEqual(tableChangeDraft(view, file, { sheet: 0, at: 2, change: { row: true } }, 'keep', plain), {
    fields: {
      range: 'A3:B3',
      values: [['Toys', '90']],
      side: 'new',
      lines: { side: 'new', start: 3, end: 3 },
      diffLines: [{ kind: '+', old: null, new: 3, text: 'Toys,90' }],
    },
    text: 'Keep this change.',
  });
  assert.deepEqual(tableChangeDraft(view, file, { sheet: 0, at: 3, change: { row: true } }, 'undo', git).fields, {
    range: 'A3:B3',
    values: [['Vet', '20']],
    side: 'old',
    lines: { side: 'old', start: 3, end: 3 },
    diffLines: [{ kind: '-', old: 3, new: null, text: 'Vet,20' }],
  });
});

test('placement: file comments and outdated line comments at the top, line comments under the row holding their last line', () => {
  const { file, view } = csv('Item,Amount\nFood,10\nVet,20\n', 'Item,Amount\nFood,12\nVet,20\n');
  const onFile = comment(1, {});
  const onLines = comment(2, { lines: { side: 'new', start: 2, end: 3 }, diffLines: [
    { kind: '+', old: null, new: 2, text: 'Food,12' }, { kind: ' ', old: 3, new: 3, text: 'Vet,20' },
  ] });
  const outdated = comment(3, { lines: { side: 'new', start: 2, end: 2 }, diffLines: [{ kind: '+', old: null, new: 2, text: 'Food,99' }] });
  const placed = placeTableComments(view, file, [onFile, onLines, outdated], true);

  assert.deepEqual(placed.top.map(({ comment: { key }, located }) => [key, located.state]), [[1, 'file'], [3, 'outdated']]);
  assert.deepEqual(under(placed), [[0, [[2, [2]]]]]);
  assert.deepEqual(placed.highlights, []);
});

test('placement: a CSV range with lines goes under its last row and highlights its rows in its columns, following its lines when moved', () => {
  const before = csv('Item,Amount\nFood,10\nVet,20\n', 'Item,Amount\nFood,12\nVet,25\n');
  const draft = cellFields(before.view, before.file, rect([1, 2], [1, 1]), plain).fields;
  const after = csv('Item,Amount\nRent,30\nFood,10\nVet,20\n', 'Item,Amount\nRent,30\nFood,12\nVet,25\n');
  const inPlace = placeTableComments(before.view, before.file, [comment(null, draft)], true);
  const moved = placeTableComments(after.view, after.file, [comment(4, draft)], true);

  assert.deepEqual(draft.range, 'B2:B3');
  assert.deepEqual(under(inPlace), [[0, [[2, [null]]]]]);
  assert.equal(inPlace.under.get(0).get(2)[0].located.state, 'inPlace');
  assert.deepEqual(inPlace.highlights, [{ key: null, sheet: 0, items: [1, 2], columns: [1] }]);
  assert.deepEqual(under(moved), [[0, [[3, [4]]]]]);
  assert.equal(moved.under.get(0).get(3)[0].located.state, 'moved');
  assert.deepEqual(moved.highlights, [{ key: 4, sheet: 0, items: [2, 3], columns: [1] }]);
});

test('placement: a range without lines is found by its rows and columns on its side, and by its values when it has them', () => {
  const table = tableDiff(rows(['Item', 'Amount'], ['Food', '10'], ['Vet', '20']), rows(['Item', 'Amount'], ['Food', '12'], ['Toys', '5'], ['Vet', '20']));
  const view = book(table);
  const comments = [
    comment(1, { file: 'b.xlsx', sheet: 'Budget', range: 'A2:B3', side: 'new' }),
    comment(2, { file: 'b.xlsx', sheet: 'Budget', range: 'B2', values: [['10']], side: 'old' }),
    comment(3, { file: 'b.xlsx', sheet: 'Budget', range: 'B2', values: [['10']], side: 'new' }),
    comment(4, { file: 'b.xlsx', sheet: 'Other', range: 'A1', side: 'new' }),
    comment(5, { file: 'b.xlsx', sheet: 'Budget', range: 'C9:D9', side: 'new' }),
  ];
  const placed = placeTableComments(view, null, comments, false);

  assert.deepEqual(placed.top.map(({ comment: { key }, located }) => [key, located.state]), [[3, 'changedSince'], [4, 'changedSince'], [5, 'changedSince']]);
  assert.deepEqual(under(placed), [[0, [[2, [1]], [1, [2]]]]]);
  assert.deepEqual(placed.highlights, [
    { key: 1, sheet: 0, items: [1, 2], columns: [0, 1] },
    { key: 2, sheet: 0, items: [1], columns: [1] },
  ]);
});

test('placement: a sheet\'s comment goes under its heading by its name on its side, else to the top', () => {
  const view = {
    kind: 'table',
    ...workbookDiff({ sheets: [sheet('Notes', '1', [['a']])] }, { sheets: [sheet('Assumptions', '1', [['a']]), sheet('Q3', '3', [['c']])] }),
  };
  const comments = [
    comment(1, { file: 'b.xlsx', sheet: 'Q3', side: 'new' }),
    comment(2, { file: 'b.xlsx', sheet: 'Notes', side: 'old' }),
    comment(3, { file: 'b.xlsx', sheet: 'Q3', side: 'old' }),
    comment(4, { file: 'b.xlsx', sheet: 'Assumptions', side: 'new' }),
  ];
  const placed = placeTableComments(view, null, comments, false);

  assert.deepEqual([...placed.headings].map(([at, entries]) => [at, keys(entries)]), [[1, [1]], [0, [2, 4]]]);
  assert.deepEqual(placed.top.map(({ comment: { key }, located }) => [key, located.state]), [[3, 'changedSince']]);
});

test('Fix two claim amounts: a changed amount\'s cell gives its range, value and record\'s lines, and its draft', () => {
  const { file, view } = recordedCsv('Fix two claim amounts');
  const luna = atOf(view.sheets[0].table, 'C-1004');
  const fields = {
    range: 'D5',
    values: [['321.75']],
    side: 'new',
    lines: { side: 'new', start: 5, end: 5 },
    diffLines: [
      { kind: '-', old: 5, new: null, text: 'C-1004,Luna,Cat,312.75,2024-01-09,Pending' },
      { kind: '+', old: null, new: 5, text: 'C-1004,Luna,Cat,321.75,2024-01-09,Pending' },
    ],
  };

  assert.deepEqual(cellFields(view, file, rect([luna, luna], [3, 3]), plain), { fields });
  assert.deepEqual(tableChangesOf(view, 0, luna), [{ column: 3 }]);
  assert.deepEqual(tableChangeDraft(view, file, { sheet: 0, at: luna, change: { column: 3 } }, 'undo', plain), { fields, text: 'Undo this change.' });
});

test('Fix two claim amounts: the removed claim\'s draft is its old row, on the line after its record number past a two-line record', () => {
  const { file, view } = recordedCsv('Fix two claim amounts');
  const saffron = atOf(view.sheets[0].table, 'C-1026');
  const { fields } = tableChangeDraft(view, file, { sheet: 0, at: saffron, change: { row: true } }, 'undo', plain);

  assert.deepEqual([fields.range, fields.values, fields.side, fields.lines], [
    'A27:F27', [['C-1026', 'Saffron', 'Cat', '64.90', '2024-02-17', 'Paid']], 'old', { side: 'old', start: 28, end: 28 },
  ]);
});

test('Add a region column: the added column\'s cells are on new', () => {
  const { file, view } = recordedCsv('Add a region column');
  const maple = atOf(view.sheets[0].table, 'C-1008');

  assert.deepEqual(cellFields(view, file, rect([0, maple], [3, 3]), plain).fields.range, 'D1:D9');
  assert.deepEqual(cellFields(view, file, rect([maple, maple], [3, 3]), plain).fields.values, [['West']]);
  assert.equal(cellFields(view, file, rect([maple, maple], [3, 3]), plain).fields.side, 'new');
});

test('Update the budget: a range across the added line, and placement by sheet names and values on each side', async () => {
  const view = await budget();
  const comments = [
    comment(1, { file: 'reports/budget.xlsx', sheet: 'Budget', range: 'B5', values: [['24000']], side: 'new' }),
    comment(2, { file: 'reports/budget.xlsx', sheet: 'Budget', range: 'B12', values: [['2024-01-15']], side: 'old' }),
    comment(3, { file: 'reports/budget.xlsx', sheet: 'Notes', range: 'A2', values: [['Review with finance each quarter.']], side: 'old' }),
    comment(4, { file: 'reports/budget.xlsx', sheet: 'Q3', side: 'new' }),
  ];
  const placed = placeTableComments(view, null, comments, false);

  assert.deepEqual(cellFields(view, null, rect([11, 12], [0, 1]), plain).fields, {
    sheet: 'Budget', range: 'A12:B13', values: [['Pet food samples', '3200'], ['Review date', '2024-04-15']], side: 'new',
  });
  assert.deepEqual([tableChangesOf(view, 0, 4), tableChangesOf(view, 0, 11), tableChangesOf(view, 1, 0), tableChangesOf(view, 2, 1)], [
    [{ column: 1 }], [{ row: true }], [], [],
  ]);
  assert.deepEqual(placed.top.map(({ comment: { key }, located }) => [key, located.state]), [[1, 'changedSince']]);
  assert.deepEqual(under(placed), [[0, [[12, [2]]]], [1, [[1, [3]]]]]);
  assert.deepEqual([...placed.headings].map(([at, entries]) => [at, keys(entries)]), [[2, [4]]]);
  assert.deepEqual(placed.highlights, [{ key: 2, sheet: 0, items: [12], columns: [1] }, { key: 3, sheet: 1, items: [1], columns: [0] }]);
});
