import { test } from 'node:test';
import assert from 'node:assert/strict';
import { csvDelimiter, CsvError, parseCsv } from '../js/csv.js';

const cells = (records) => records.map((record) => record.cells);

test('a tsv or tab file is tab-delimited, whatever its text, ignoring the extension\'s case', () => {
  assert.equal(csvDelimiter('data/breeds.tsv', 'a,b,c\n'), '\t');
  assert.equal(csvDelimiter('data/BREEDS.TAB', 'a;b;c\n'), '\t');
});

test('a csv file is comma-delimited unless its first record has more semicolons than commas outside quotes', () => {
  assert.equal(csvDelimiter('claims.csv', 'Claim,Pet,Amount\n'), ',');
  assert.equal(csvDelimiter('claims.csv', 'Claim;Pet;Amount\n1;2,5;3\n'), ';');
  assert.equal(csvDelimiter('claims.csv', 'Claim;Pet,Amount\n'), ',');
  assert.equal(csvDelimiter('claims.csv', '"a;b;c",d\n'), ',');
  assert.equal(csvDelimiter('claims.csv', '"a,\nb,c";d;e\n'), ';');
  assert.equal(csvDelimiter('claims.csv', ''), ',');
});

test('records split on the delimiter, numbered from 1 with their line', () => {
  assert.deepEqual(parseCsv('Claim,Pet\nC-1,Biscuit\n', ','), [
    { number: 1, cells: ['Claim', 'Pet'], lines: [1, 1] },
    { number: 2, cells: ['C-1', 'Biscuit'], lines: [2, 2] },
  ]);
  assert.deepEqual(cells(parseCsv('a\tb, c\n', '\t')), [['a', 'b, c']]);
  assert.deepEqual(cells(parseCsv('a;b\n', ';')), [['a', 'b']]);
});

test('empty fields are empty strings, at either end and between delimiters', () => {
  assert.deepEqual(cells(parseCsv(',a,,b,\n', ',')), [['', 'a', '', 'b', '']]);
});

test('quoted fields hold the delimiter and doubled quotes', () => {
  assert.deepEqual(cells(parseCsv('"Bean, the second","say ""hi""",""\n', ',')), [['Bean, the second', 'say "hi"', '']]);
});

test('a quoted line break keeps the record whole across its two lines', () => {
  const records = parseCsv('id,status\nC-1012,"Pending\nawaiting vet notes"\nC-1013,Paid\n', ',');

  assert.deepEqual(records[1], { number: 2, cells: ['C-1012', 'Pending\nawaiting vet notes'], lines: [2, 3] });
  assert.deepEqual(records[2], { number: 3, cells: ['C-1013', 'Paid'], lines: [4, 4] });
});

test('CRLF line ends end records, and stay inside quotes', () => {
  assert.deepEqual(parseCsv('a,b\r\n"c\r\nd",e\r\n', ','), [
    { number: 1, cells: ['a', 'b'], lines: [1, 1] },
    { number: 2, cells: ['c\r\nd', 'e'], lines: [2, 3] },
  ]);
});

test('a byte order mark is dropped', () => {
  assert.deepEqual(cells(parseCsv('\uFEFFClaim,Pet\n', ',')), [['Claim', 'Pet']]);
  assert.deepEqual(cells(parseCsv('\uFEFF"Claim",Pet\n', ',')), [['Claim', 'Pet']]);
});

test('blank lines are not records, and count as lines', () => {
  assert.deepEqual(parseCsv('a\n\nb\r\n\r\n', ','), [
    { number: 1, cells: ['a'], lines: [1, 1] },
    { number: 2, cells: ['b'], lines: [3, 3] },
  ]);
  assert.deepEqual(parseCsv('', ','), []);
  assert.deepEqual(parseCsv('\n\n', ','), []);
});

test('the last record needs no final line break', () => {
  assert.deepEqual(cells(parseCsv('a,b\nc,d', ',')), [['a', 'b'], ['c', 'd']]);
  assert.deepEqual(cells(parseCsv('a,"b"', ',')), [['a', 'b']]);
});

test('a quote inside an unquoted field is kept as text', () => {
  assert.deepEqual(cells(parseCsv('5" screen,a"b\n', ',')), [['5" screen', 'a"b']]);
});

function refuses(reason, line) {
  return (error) => {
    assert.ok(error instanceof CsvError, `expected a CsvError, got ${error}`);
    assert.deepEqual([error.reason, error.line], [reason, line], error.message);
    return true;
  };
}

test('an unclosed quote is refused at the line it opens on', () => {
  assert.throws(() => parseCsv('a,b\nc,"d\ne\nf\n', ','), refuses('unclosedQuote', 2));
});

test('text after a closing quote is refused at its line', () => {
  assert.throws(() => parseCsv('a,b\n"c\nd"e,f\n', ','), refuses('textAfterQuote', 3));
  assert.throws(() => parseCsv('"a" ,b\n', ','), refuses('textAfterQuote', 1));
});
