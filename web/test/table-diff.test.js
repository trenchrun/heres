import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { countsText, csvDiff, foldRows, gridItems, shownText, tableDiff, workbookDiff } from '../js/table-diff.js';
import { readWorkbook } from '../js/workbook.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recordedContent, recordedDiff } from './helpers.js';

const data = loadFixtures('data');

const rows = (...records) => records.map((cells, index) => ({ number: index + 1, cells }));
const numbered = (count, offset = 0) => Array.from({ length: count }, (_, index) => [String(index + offset), String(index + offset + 0.5)]);
const columns = (table) => table.columns.map((column) => [column.letter, column.status, column.old, column.new]);
const kinds = (table) => table.items.map((item) => item.kind);
const firsts = (table) => table.items.map((item) => `${item.kind[0]}:${item.cells[0].text}`);
const flat = (items) => items.map((item) => (item.kind === 'fold' ? `fold ${item.items.length}` : item.number));

function patch(path, ...lines) {
  const oldCount = lines.filter((line) => line[0] !== '+').length;
  const newCount = lines.filter((line) => line[0] !== '-').length;
  const header = `@@ -${oldCount === 0 ? 0 : 1},${oldCount} +${newCount === 0 ? 0 : 1},${newCount} @@`;
  return parsePatch([`diff --git a/${path} b/${path}`, `--- a/${path}`, `+++ b/${path}`, header, ...lines, ''].join('\n'))[0];
}

function recordedTable(subject, path) {
  const { diff } = recordedDiff(data, subject, path, { full: true });
  return { file: findPatch(parsePatch(diff), path), result: csvDiff(findPatch(parsePatch(diff), path), path) };
}

test('a first row of distinct, non-empty texts is a header, and pairs with the other side\'s as an item of its own', () => {
  const table = tableDiff(rows(['Claim', 'Amount'], ['C-1', '10']), rows(['Claim', 'Amount'], ['C-1', '12']));

  assert.deepEqual(table.header.cells.map((cell) => cell.text), ['Claim', 'Amount']);
  assert.deepEqual([table.header.number, table.header.oldNumber], [1, 1]);
  assert.deepEqual(table.items.map((item) => item.number), [2]);
});

test('a first row with only numbers, a duplicate text or an empty cell isn\'t a header', () => {
  for (const first of [['1', '2.5'], ['Amount', 'Amount'], ['Claim', ' '], []]) {
    const table = tableDiff(rows(first, ['a', 'b']), rows(first, ['a', 'b']));

    assert.equal(table.header, null, JSON.stringify(first));
    assert.equal(table.items.length, 2, JSON.stringify(first));
  }
});

test('columns pair by header text, in the new side\'s order', () => {
  const table = tableDiff(rows(['Claim', 'Pet', 'Amount'], ['C-1', 'Biscuit', '10']), rows(['Claim', 'Amount', 'Pet'], ['C-1', '10', 'Biscuit']));

  assert.deepEqual(columns(table), [['A', 'paired', 0, 0], ['B', 'paired', 2, 1], ['C', 'paired', 1, 2]]);
  assert.deepEqual(kinds(table), ['unchanged']);
});

test('a renamed header pairs by position among the unpaired columns after the same paired column, and shows changed', () => {
  const table = tableDiff(
    rows(['Claim', 'Cost', 'Notes', 'Status'], ['C-1', '10', 'n', 'Paid']),
    rows(['Claim', 'Amount (EUR)', 'Status'], ['C-1', '10', 'Paid']),
  );

  assert.deepEqual(columns(table), [['A', 'paired', 0, 0], ['B', 'paired', 1, 1], ['C', 'removed', 2, null], ['C', 'paired', 3, 2]]);
  assert.deepEqual(table.header.cells[1], { text: 'Amount (EUR)', status: 'changed', old: 'Cost' });
  assert.equal(table.header.kind, 'changed');
});

test('unpaired columns after different paired columns don\'t pair', () => {
  const table = tableDiff(rows(['Claim', 'Old', 'Pet'], ['C-1', 'x', 'Biscuit']), rows(['Claim', 'Pet', 'New'], ['C-1', 'Biscuit', 'y']));

  assert.deepEqual(columns(table), [['A', 'paired', 0, 0], ['B', 'removed', 1, null], ['B', 'paired', 2, 1], ['C', 'added', null, 2]]);
});

test('a removed column goes after the column paired with its old left neighbour, or first', () => {
  const after = tableDiff(rows(['Claim', 'Region', 'Amount'], ['C-1', 'North', '10']), rows(['Claim', 'Amount'], ['C-1', '10']));
  const first = tableDiff(rows(['Region', 'Claim'], ['North', 'C-1']), rows(['Claim', 'Pet'], ['C-1', 'Biscuit']));

  assert.deepEqual(columns(after), [['A', 'paired', 0, 0], ['B', 'removed', 1, null], ['B', 'paired', 2, 1]]);
  assert.deepEqual(columns(first), [['A', 'removed', 0, null], ['A', 'paired', 1, 0], ['B', 'added', null, 1]]);
  assert.deepEqual(after.items[0].cells, [
    { text: 'C-1', status: 'same' },
    { text: 'North', status: 'removed' },
    { text: '10', status: 'same' },
  ]);
});

test('without a header on both sides, columns pair by position and the wider side\'s extra columns are added or removed', () => {
  const wider = tableDiff(rows(['1', '2'], ['3', '4']), rows(['1', '2', '9'], ['3', '4']));
  const narrower = tableDiff(rows(['Claim', 'Pet', 'Amount']), rows(['1', '2']));

  assert.deepEqual(columns(wider), [['A', 'paired', 0, 0], ['B', 'paired', 1, 1], ['C', 'added', null, 2]]);
  assert.deepEqual(wider.items[1].cells[2], { text: '', status: 'added' });
  assert.deepEqual(columns(narrower), [['A', 'paired', 0, 0], ['B', 'paired', 1, 1], ['C', 'removed', 2, null]]);
});

test('rows with equal cells in the paired columns are unchanged, and a row with a changed cell pairs as changed', () => {
  const table = tableDiff(
    rows(['Claim', 'Amount'], ['C-1', '10'], ['C-2', '20'], ['C-3', '30']),
    rows(['Claim', 'Amount'], ['C-1', '10'], ['C-2', '25'], ['C-3', '30']),
  );

  assert.deepEqual(kinds(table), ['unchanged', 'changed', 'unchanged']);
  assert.deepEqual(table.items[1].cells, [{ text: 'C-2', status: 'same' }, { text: '25', status: 'changed', old: '20' }]);
  assert.deepEqual([table.items[1].number, table.items[1].oldNumber], [3, 3]);
});

test('a row inserted before a changed one is added, and the changed row still pairs', () => {
  const table = tableDiff(
    rows(['Claim', 'Pet', 'Amount'], ['C-1', 'Biscuit', '10'], ['C-2', 'Miso', '20'], ['C-3', 'Pepper', '30']),
    rows(['Claim', 'Pet', 'Amount'], ['C-1', 'Biscuit', '10'], ['C-9', 'Benny', '90'], ['C-2', 'Miso', '25'], ['C-3', 'Pepper', '30']),
  );

  assert.deepEqual(firsts(table), ['u:C-1', 'a:C-9', 'c:C-2', 'u:C-3']);
  assert.deepEqual(table.items.map((item) => [item.number, item.oldNumber]), [[2, 2], [3, null], [4, 3], [5, 4]]);
});

test('a removed row pairs only with a row at least half alike, with one cell equal', () => {
  const header = ['Claim', 'Pet', 'Amount', 'Status'];
  const half = tableDiff(rows(header, ['C-1', 'Miso', '20', 'Paid']), rows(header, ['C-1', 'Miso', '25', 'Due']));
  const less = tableDiff(rows(header, ['C-1', 'Miso', '20', 'Paid']), rows(header, ['C-1', 'Nori', '25', 'Due']));

  assert.deepEqual(kinds(half), ['changed']);
  assert.deepEqual(kinds(less), ['added', 'removed']);
});

test('a removed row looks for its pair at most 50 added rows ahead', () => {
  const added = (count) => Array.from({ length: count }, (_, index) => [`N-${index}`, `new ${index}`]);
  const within = tableDiff(rows(['Claim', 'Pet'], ['C-1', 'Miso']), rows(['Claim', 'Pet'], ...added(49), ['C-1', 'Nori']));
  const beyond = tableDiff(rows(['Claim', 'Pet'], ['C-1', 'Miso']), rows(['Claim', 'Pet'], ...added(50), ['C-1', 'Nori']));

  assert.deepEqual(firsts(within).slice(-1), ['c:C-1']);
  assert.deepEqual(firsts(beyond).slice(-2), ['a:C-1', 'r:C-1']);
});

test('over 2,000 edits, rows pair by position instead of the edit script', () => {
  const unlike = (count) => tableDiff(rows(...numbered(count)), rows(...numbered(count, 1e6)));

  assert.deepEqual(new Set(kinds(unlike(1000))), new Set(['removed', 'added']));
  assert.deepEqual(new Set(kinds(unlike(1001))), new Set(['changed']));
  assert.equal(unlike(1001).items[0].cells[0].old, '0');
});

test('by position, the longer side\'s extra rows are removed or added', () => {
  const table = tableDiff(rows(...numbered(1003)), rows(...numbered(1001, 1e6)));

  assert.deepEqual(kinds(table).slice(-3), ['changed', 'removed', 'removed']);
});

test('a removed row goes just before the first pair after it on the old side, else after the gap\'s last row', () => {
  const header = ['Claim', 'Pet', 'Amount'];
  const table = tableDiff(
    rows(header, ['C-1', 'Biscuit', '10'], ['C-2', 'Miso', '20'], ['C-3', 'Pepper', '30'], ['C-4', 'Luna', '40'], ['C-5', 'Bean', '50']),
    rows(header, ['C-1', 'Biscuit', '10'], ['C-9', 'Benny', '90'], ['C-3', 'Pepper', '35'], ['C-5', 'Bean', '50']),
  );

  assert.deepEqual(firsts(table), ['u:C-1', 'a:C-9', 'r:C-2', 'c:C-3', 'r:C-4', 'u:C-5']);
  assert.deepEqual(table.items.map((item) => item.number), [2, 3, 3, 4, 5, 5]);
});

test('a spreadsheet cell whose formula changed but whose text didn\'t is changed, with both formulas', () => {
  const table = tableDiff(
    [{ number: 1, cells: ['Largest line', '118000'], formulas: [null, 'MAX(B2:B11)'] }],
    [{ number: 1, cells: ['Largest line', '118000'], formulas: [null, 'MAX(B2:B12)'] }],
  );

  assert.deepEqual(table.header.cells[1], { text: '118000', status: 'changed', old: '118000', formula: { old: 'MAX(B2:B11)', new: 'MAX(B2:B12)' } });
  assert.equal(table.counts.cells, 1);
});

test('counts are the changed cells, header cells included, and the added and removed rows and columns', () => {
  const table = tableDiff(
    rows(['Claim', 'Cost', 'Region', 'Status'], ['C-1', '10', 'North', 'Paid'], ['C-2', '20', 'South', 'Paid'], ['C-3', '30', 'East', 'Paid']),
    rows(['Claim', 'Amount', 'Status', 'Pet'], ['C-1', '12', 'Paid', 'Biscuit'], ['C-3', '30', 'Paid', 'Pepper'], ['C-4', '40', 'Due', 'Luna'],
      ['C-5', '50', 'Due', 'Bean']),
  );

  assert.deepEqual(table.counts, { cells: 2, rowsAdded: 2, rowsRemoved: 1, columnsAdded: 1, columnsRemoved: 1 });
});

test('an added table\'s rows and columns are all added, with its header, and a deleted one\'s all removed', () => {
  const added = tableDiff([], rows(['Claim', 'Pet'], ['C-1', 'Biscuit']));
  const deleted = tableDiff(rows(['1', '2'], ['3', '4']), []);

  assert.equal(added.header.kind, 'added');
  assert.deepEqual(added.header.cells, [{ text: 'Claim', status: 'added' }, { text: 'Pet', status: 'added' }]);
  assert.deepEqual(kinds(added), ['added']);
  assert.deepEqual(added.counts, { cells: 0, rowsAdded: 1, rowsRemoved: 0, columnsAdded: 2, columnsRemoved: 0 });
  assert.equal(deleted.header, null);
  assert.deepEqual(kinds(deleted), ['removed', 'removed']);
  assert.deepEqual(columns(deleted), [['A', 'removed', 0, null], ['B', 'removed', 1, null]]);
});

test('gridItems lists a table\'s header first, then its rows, and only its rows without a header', () => {
  const headed = tableDiff(rows(['Claim', 'Pet'], ['C-1', 'Biscuit']), rows(['Claim', 'Pet'], ['C-1', 'Luna']));
  const bare = tableDiff(rows(['1', '2']), rows(['1', '3']));

  assert.deepEqual(gridItems(headed), [headed.header, ...headed.items]);
  assert.deepEqual(gridItems(bare), bare.items);
});

const none = { cells: 0, rowsAdded: 0, rowsRemoved: 0, columnsAdded: 0, columnsRemoved: 0 };

test('countsText names each count that isn\'t zero, in order, in both vocabularies', () => {
  for (const words of [WORDS.gitTerms, WORDS.plainWords]) {
    assert.equal(countsText({ cells: 12, rowsAdded: 3, rowsRemoved: 2, columnsAdded: 4, columnsRemoved: 1 }, words),
      '12 cells changed, 3 rows added, 2 rows removed, 4 columns added, 1 column removed');
    assert.equal(countsText({ ...none, cells: 1, rowsAdded: 1, rowsRemoved: 1, columnsAdded: 1 }, words),
      '1 cell changed, 1 row added, 1 row removed, 1 column added');
    assert.equal(countsText({ ...none, rowsRemoved: 5, columnsRemoved: 2 }, words), '5 rows removed, 2 columns removed');
  }
});

test('countsText is empty when nothing changed', () => {
  assert.equal(countsText(none, WORDS.gitTerms), '');
  assert.equal(countsText(none, WORDS.plainWords), '');
});

test('shownText keeps a text of 199 or 200 characters whole, and cuts one of 201 to 200 with an ellipsis and its full text', () => {
  const [short, whole, long] = [199, 200, 201].map((length) => 'a'.repeat(length - 1) + 'b');

  assert.deepEqual(shownText(short), { text: short, full: null });
  assert.deepEqual(shownText(whole), { text: whole, full: null });
  assert.deepEqual(shownText(long), { text: `${'a'.repeat(199)}…`, full: long });
});

test('shownText shows line breaks, tabs and runs of spaces as one space', () => {
  assert.deepEqual(shownText('12 Elm St\r\nApt 4'), { text: '12 Elm St Apt 4', full: null });
  assert.deepEqual(shownText('a \t  b\n\nc'), { text: 'a b c', full: null });
});

test('shownText counts characters after joining whitespace, and never splits a character made of two code units', () => {
  assert.deepEqual(shownText(`${'a'.repeat(100)}\n\n\n${'b'.repeat(99)}`), { text: `${'a'.repeat(100)} ${'b'.repeat(99)}`, full: null });
  const emoji = '🐶'.repeat(201);

  assert.deepEqual(shownText(emoji), { text: `${'🐶'.repeat(199)}…`, full: emoji });
});

function changedAt(count, ...changed) {
  return tableDiff(rows(...numbered(count)), rows(...numbered(count).map((cells, index) => (changed.includes(index) ? [cells[0], 'x'] : cells))));
}

test('foldRows folds unchanged rows more than two rows from a change, keeping two at the table\'s start and end', () => {
  assert.deepEqual(flat(foldRows(changedAt(20, 10).items)), [1, 2, 'fold 6', 9, 10, 11, 12, 13, 'fold 5', 19, 20]);
});

test('foldRows folds a stretch between changes only when it hides at least four rows', () => {
  assert.deepEqual(flat(foldRows(changedAt(12, 0, 9).items)), [1, 2, 3, 'fold 4', 8, 9, 10, 11, 12]);
  assert.deepEqual(flat(foldRows(changedAt(11, 0, 8).items)), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]);
});

test('foldRows keeps a row showing a kept hunk row open, splitting its fold', () => {
  const table = tableDiff(rows(...numbered(20)).map((row, index) => ({ ...row, rows: [index] })), rows(...numbered(20)).map((row, index) => ({
    ...row, cells: index === 0 ? ['0', 'x'] : row.cells, rows: [index],
  })));

  assert.deepEqual(flat(foldRows(table.items, [10])), [1, 2, 3, 'fold 7', 11, 'fold 7', 19, 20]);
});

test('foldRows keeps a held row open, splitting its fold, for rows without hunk rows', () => {
  const table = changedAt(30, 0);

  assert.deepEqual(flat(foldRows(table.items, [], new Set([table.items[15]]))), [1, 2, 3, 'fold 12', 16, 'fold 12', 29, 30]);
});

test('a table without changes folds nothing', () => {
  assert.equal(foldRows(changedAt(20).items).length, 20);
});

test('csvDiff is not whole for a patch with two hunks', () => {
  const two = parsePatch('diff --git a/c.csv b/c.csv\n--- a/c.csv\n+++ b/c.csv\n@@ -1,1 +1,1 @@\n-a\n+b\n@@ -9,1 +9,1 @@\n-c\n+d\n')[0];

  assert.deepEqual(csvDiff(two, 'c.csv'), { whole: false });
});

test('csvDiff names the side, reason and line of a side that can\'t be read', () => {
  const result = csvDiff(patch('c.csv', ' Claim,Status', '-C-1,Paid', '+C-1,"Paid', '+C-2,Due'), 'c.csv');

  assert.deepEqual(result, { whole: true, error: { side: 'new', reason: 'unclosedQuote', line: 2 } });
});

test('csvDiff reads each side with its own delimiter', () => {
  const { table } = csvDiff(patch('c.csv', '-Claim,Amount', '-C-1,10', '+Claim;Amount', '+C-1;12'), 'c.csv');

  assert.deepEqual(table.items[0].cells, [{ text: 'C-1', status: 'same' }, { text: '12', status: 'changed', old: '10' }]);
});

test('csvDiff\'s status is added or removed when every item is, else changed', () => {
  assert.equal(csvDiff(patch('c.csv', '+Claim,Pet', '+C-1,Biscuit'), 'c.csv').status, 'added');
  assert.equal(csvDiff(patch('c.csv', '+Claim,Pet'), 'c.csv').status, 'added');
  assert.equal(csvDiff(patch('c.csv', '-1,2'), 'c.csv').status, 'removed');
  assert.equal(csvDiff(patch('c.csv', ' Claim,Pet', '+C-1,Biscuit'), 'c.csv').status, 'changed');
});

test('a CSV row carries the hunk rows of its lines on each side', () => {
  const { table } = csvDiff(patch('c.csv', ' Claim,Status', '-C-1,"Pending', '-awaiting notes"', '+C-1,"Paid', '+in full"', ' C-2,Paid'), 'c.csv');

  assert.deepEqual(table.header.rows, [0]);
  assert.deepEqual(table.items.map((item) => [item.kind, item.rows]), [['changed', [1, 2, 3, 4]], ['unchanged', [5]]]);
});

test('Fix two claim amounts: two changed amounts, a removed claim and two added after Fig', () => {
  const { result } = recordedTable('Fix two claim amounts', 'data/claims.csv');
  const changes = result.table.items.filter((item) => item.kind !== 'unchanged');

  assert.equal(result.status, 'changed');
  assert.deepEqual(changes.map((item) => [item.kind, item.cells[0].text, item.cells.find((cell) => cell.status === 'changed')?.old ?? null]), [
    ['changed', 'C-1004', '312.75'],
    ['changed', 'C-1019', '870.00'],
    ['removed', 'C-1026', null],
    ['added', 'C-1031', null],
    ['added', 'C-1032', null],
  ]);
  assert.deepEqual(changes[0].cells[3], { text: '321.75', status: 'changed', old: '312.75' });
  assert.deepEqual(result.table.items.map((item) => item.cells[0].text).slice(24, 31), ['C-1025', 'C-1026', 'C-1027', 'C-1028', 'C-1031', 'C-1032', 'C-1029']);
  assert.deepEqual(result.table.counts, { cells: 2, rowsAdded: 2, rowsRemoved: 1, columnsAdded: 0, columnsRemoved: 0 });
});

test('Fix two claim amounts: Hazel\'s two-line record carries the hunk rows of both its lines', () => {
  const { file, result } = recordedTable('Fix two claim amounts', 'data/claims.csv');
  const hazel = result.table.items.find((item) => item.cells[0].text === 'C-1012');

  assert.equal(hazel.cells[5].text, 'Pending\nawaiting vet notes');
  assert.deepEqual(hazel.rows.map((row) => file.hunks[0].lines[row].text), ['C-1012,Hazel,Dog,780.00,2024-01-24,"Pending', 'awaiting vet notes"']);
});

test('Add a region column: the added column after Species, and only the edited claim changed', () => {
  const { result } = recordedTable('Add a region column', 'data/claims.csv');
  const changed = result.table.items.filter((item) => item.kind !== 'unchanged');

  assert.deepEqual(columns(result.table)[3], ['D', 'added', null, 3]);
  assert.deepEqual(result.table.header.cells[3], { text: 'Region', status: 'added' });
  assert.deepEqual(changed.map((item) => [item.cells[0].text, item.cells[6]]), [['C-1008', { text: 'Paid', status: 'changed', old: 'Pending' }]]);
  assert.deepEqual(result.table.counts, { cells: 1, rowsAdded: 0, rowsRemoved: 0, columnsAdded: 1, columnsRemoved: 0 });
});

test('Fix a breed and scale the deploy: one TSV cell', () => {
  const { result } = recordedTable('Fix a breed and scale the deploy', 'data/breeds.tsv');
  const changed = result.table.items.filter((item) => item.kind !== 'unchanged');

  assert.deepEqual(changed.map((item) => item.cells), [[
    { text: 'Siamese', status: 'changed', old: 'Siamse' },
    { text: 'Cat', status: 'same' },
    { text: 'Medium', status: 'same' },
    { text: '15–20', status: 'same' },
  ]]);
  assert.equal(result.table.counts.cells, 1);
});

test('the first claims file is an added table with its header', () => {
  const { result } = recordedTable('Start the data folder', 'data/claims.csv');

  assert.equal(result.status, 'added');
  assert.equal(result.table.header.cells[0].text, 'Claim');
  assert.equal(result.table.items.length, 30);
});

const sheet = (name, sheetId, records) => ({
  name,
  sheetId,
  shown: true,
  rows: records.map((cells, index) => ({ number: index + 1, cells: new Map(cells.map((text, column) => [column + 1, { text, formula: null }])) })),
  columns: Math.max(0, ...records.map((cells) => cells.length)),
});
const chart = (name, sheetId) => ({ name, sheetId, shown: false });
const statuses = (book) => book.sheets.map((entry) => [entry.name, entry.oldName, entry.status, entry.shown]);

test('sheets pair by name, then by sheetId, a pair with different names renamed', () => {
  const book = workbookDiff(
    { sheets: [sheet('Budget', '1', [['Item']]), sheet('Notes', '2', [['a']])] },
    { sheets: [sheet('Notes', '5', [['a']]), sheet('Plan', '1', [['Item']])] },
  );

  assert.deepEqual(statuses(book), [['Notes', null, 'unchanged', true], ['Plan', 'Budget', 'renamed', true]]);
});

test('a renamed sheet whose cells changed is changed, keeping its old name', () => {
  const book = workbookDiff({ sheets: [sheet('Notes', '2', [['a']])] }, { sheets: [sheet('Assumptions', '2', [['b']])] });

  assert.deepEqual(statuses(book), [['Assumptions', 'Notes', 'changed', true]]);
  assert.equal(book.sheets[0].table.counts.cells, 1);
});

test('added and removed sheets follow the new order, each removed one after its old predecessor', () => {
  const book = workbookDiff(
    { sheets: [sheet('Gone first', '9', [['x']]), sheet('Budget', '1', [['Item']]), sheet('Gone', '2', [['x']]), sheet('Also gone', '3', [['y']])] },
    { sheets: [sheet('New', '4', [['z']]), sheet('Budget', '1', [['Item']]), sheet('Q3', '5', [['Month']])] },
  );

  assert.deepEqual(book.sheets.map((entry) => [entry.name, entry.status]), [
    ['Gone first', 'removed'], ['New', 'added'], ['Budget', 'unchanged'], ['Gone', 'removed'], ['Also gone', 'removed'], ['Q3', 'added'],
  ]);
  assert.deepEqual(kinds(book.sheets[1].table), []);
  assert.equal(book.sheets[1].table.header.kind, 'added');
});

test('a sheet without cells is named and not shown, with no table', () => {
  const book = workbookDiff({ sheets: [chart('Chart', '2')] }, { sheets: [chart('Chart', '2'), chart('Pie', '3')] });

  assert.deepEqual(statuses(book), [['Chart', null, 'unchanged', false], ['Pie', null, 'added', false]]);
  assert.deepEqual(book.sheets.map((entry) => entry.table), [null, null]);
});

test('an added or removed workbook has every sheet added or removed', () => {
  const book = { sheets: [sheet('Budget', '1', [['Item']])] };

  assert.deepEqual([workbookDiff(null, book).status, workbookDiff(null, book).sheets[0].status], ['added', 'added']);
  assert.deepEqual([workbookDiff(book, null).status, workbookDiff(book, null).sheets[0].status], ['removed', 'removed']);
  assert.equal(workbookDiff(book, book).status, 'changed');
});

test('a sheet\'s rows lay out their cells by column number, empty columns as empty strings, keeping their row numbers', () => {
  const sparse = (text) => ({ name: 'S', sheetId: '1', shown: true, columns: 3, rows: [
    { number: 1, cells: new Map([[1, { text: '1', formula: null }]]) },
    { number: 4, cells: new Map([[3, { text, formula: null }]]) },
  ] });
  const { table } = workbookDiff({ sheets: [sparse('2')] }, { sheets: [sparse('3')] }).sheets[0];

  assert.deepEqual(table.items.map((item) => [item.number, item.cells.map((cell) => cell.text)]), [[1, ['1', '', '']], [4, ['', '', '3']]]);
  assert.deepEqual(table.items[1].cells[2], { text: '3', status: 'changed', old: '2' });
});

test('Update the budget: Marketing, the date and the percent changed, two formulas changed, a line added, Notes renamed and Q3 added', async () => {
  const before = await readWorkbook(recordedContent(data, 'Start the data folder', 'reports/budget.xlsx'));
  const after = await readWorkbook(recordedContent(data, 'Update the budget', 'reports/budget.xlsx'));
  const book = workbookDiff(before, after);
  const budget = book.sheets[0].table;
  const changes = budget.items.filter((item) => item.kind !== 'unchanged')
    .map((item) => [item.kind, item.number, item.oldNumber, item.cells[0].text, item.cells[1]]);

  assert.deepEqual(statuses(book), [['Budget', null, 'changed', true], ['Assumptions', 'Notes', 'renamed', true], ['Q3', null, 'added', true]]);
  assert.deepEqual(changes, [
    ['changed', 5, 5, 'Marketing', { text: '26500', status: 'changed', old: '24000' }],
    ['added', 12, null, 'Pet food samples', { text: '3200', status: 'added' }],
    ['changed', 13, 12, 'Review date', { text: '2024-04-15', status: 'changed', old: '2024-01-15' }],
    ['changed', 14, 13, 'Growth target', { text: '10.00%', status: 'changed', old: '8.00%' }],
    ['changed', 15, 14, 'Total', { text: '280450.5', status: 'changed', old: '274750.5', formula: { old: 'SUM(B2:B11)', new: 'SUM(B2:B12)' } }],
    ['changed', 16, 15, 'Largest line', { text: '118000', status: 'changed', old: '118000', formula: { old: 'MAX(B2:B11)', new: 'MAX(B2:B12)' } }],
  ]);
  assert.deepEqual(budget.counts, { cells: 5, rowsAdded: 1, rowsRemoved: 0, columnsAdded: 0, columnsRemoved: 0 });
});
