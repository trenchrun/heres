import { test } from 'node:test';
import assert from 'node:assert/strict';
import { columnLetters, MAX_INFLATED, readWorkbook, WorkbookError } from '../js/workbook.js';
import { loadFixtures, recordedContent, zipArchive } from './helpers.js';

const MAIN = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const RELATIONSHIPS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const PACKAGE = 'http://schemas.openxmlformats.org/package/2006/relationships';

function workbookParts({ sheets, strings = null, styles = null, properties = '' }) {
  const parts = [
    {
      name: 'xl/workbook.xml',
      data: `<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\r\n<workbook xmlns="${MAIN}" xmlns:r="${RELATIONSHIPS}">${properties}<sheets>`
        + sheets.map((sheet, index) => `<sheet name="${sheet.name}" sheetId="${sheet.id ?? index + 1}" r:id="rId${index + 1}"/>`).join('')
        + '</sheets></workbook>',
    },
    {
      name: 'xl/_rels/workbook.xml.rels',
      data: `<Relationships xmlns="${PACKAGE}">`
        + sheets.map((sheet, index) => {
          const type = sheet.type ?? 'worksheet';
          return `<Relationship Id="rId${index + 1}" Type="${RELATIONSHIPS}/${type}" Target="${type}s/sheet${index + 1}.xml"/>`;
        }).join('')
        + (strings === null ? '' : `<Relationship Id="rId90" Type="${RELATIONSHIPS}/sharedStrings" Target="sharedStrings.xml"/>`)
        + (styles === null ? '' : `<Relationship Id="rId91" Type="${RELATIONSHIPS}/styles" Target="/xl/styles.xml"/>`)
        + '</Relationships>',
    },
    ...sheets.filter((sheet) => sheet.type === undefined).map((sheet) => ({
      name: `xl/worksheets/sheet${sheets.indexOf(sheet) + 1}.xml`,
      data: `<worksheet xmlns="${MAIN}"><dimension ref="A1"/><sheetData>${sheet.rows}</sheetData><pageMargins left="0.7"/></worksheet>`,
    })),
  ];
  if (strings !== null) parts.push({ name: 'xl/sharedStrings.xml', data: `<sst xmlns="${MAIN}">${strings}</sst>` });
  if (styles !== null) parts.push({ name: 'xl/styles.xml', data: `<styleSheet xmlns="${MAIN}">${styles}</styleSheet>` });
  return parts;
}

const workbookBytes = (options) => zipArchive(workbookParts(options));

function cellTexts(sheet) {
  return Object.fromEntries(sheet.rows.flatMap((row) => [...row.cells].map(([column, cell]) => [`${columnLetters(column)}${row.number}`, cell.text])));
}

async function texts(rows, options = {}) {
  const { sheets } = await readWorkbook(workbookBytes({ ...options, sheets: [{ name: 'Sheet1', rows }] }));
  return cellTexts(sheets[0]);
}

// cellXfs' indexes follow the numFmtIds listed, from 0
function styles(formats, custom = {}) {
  const numFmts = Object.entries(custom).map(([id, code]) => `<numFmt numFmtId="${id}" formatCode="${code.replaceAll('"', '&quot;')}"/>`).join('');
  return `<numFmts>${numFmts}</numFmts><cellXfs>${formats.map((id) => `<xf numFmtId="${id}" xfId="0" applyNumberFormat="1"/>`).join('')}</cellXfs>`;
}

const styled = (values) => `<row r="1">${values.map(([value, style], index) => `<c r="${columnLetters(index + 1)}1" s="${style}"><v>${value}</v></c>`)
  .join('')}</row>`;

function refuses(reason) {
  return (error) => {
    assert.ok(error instanceof WorkbookError, `expected a WorkbookError, got ${error}`);
    assert.equal(error.reason, reason, error.message);
    return true;
  };
}

test('each cell type reads as its text: shared and inline strings, formula strings, errors, ISO dates, booleans and numbers', async () => {
  const rows = '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>inline</t></is></c>'
    + '<c r="C1" t="str"><v>from formula</v></c><c r="D1" t="e"><v>#DIV/0!</v></c><c r="E1" t="d"><v>2024-01-15T00:00:00</v></c>'
    + '<c r="F1" t="b"><v>1</v></c><c r="G1" t="b"><v>0</v></c><c r="H1" t="n"><v>42</v></c><c r="I1"><v>-3.5</v></c></row>';

  assert.deepEqual(await texts(rows, { strings: '<si><t>Item</t></si>' }), {
    A1: 'Item', B1: 'inline', C1: 'from formula', D1: '#DIV/0!', E1: '2024-01-15T00:00:00', F1: 'TRUE', G1: 'FALSE', H1: '42', I1: '-3.5',
  });
});

test('rich shared and inline strings join their runs\' text, leaving out phonetic runs', async () => {
  const strings = '<si><r><rPr><b/></rPr><t>Pet </t></r><r><t xml:space="preserve">food  </t></r><rPh sb="0" eb="1"><t>ペット</t></rPh>'
    + '<phoneticPr fontId="1"/></si><si><t>A &amp; B</t><rPh sb="0" eb="1"><t>エー</t></rPh></si>';
  const rows = '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c>'
    + '<c r="C1" t="inlineStr"><is><r><t>in</t></r><r><t>line</t></r><rPh><t>x</t></rPh></is></c></row>';

  assert.deepEqual(await texts(rows, { strings }), { A1: 'Pet food  ', B1: 'A & B', C1: 'inline' });
});

test('a row lists only the cells it holds, rows without a cell are left out, and columns is the highest column with a cell', async () => {
  const rows = '<row r="1"><c r="A1" s="0"/><c r="C1"><v>1</v></c></row><row r="2"/>'
    + '<row r="4"><c r="B4" t="s"><v>1</v></c><c r="D4" t="inlineStr"><is><t></t></is></c></row><row r="5"><c r="B5"><v>2</v></c></row>';
  const { sheets } = await readWorkbook(workbookBytes({ sheets: [{ name: 'Sparse', rows }], strings: '<si><t>x</t></si><si><t/></si>' }));

  assert.deepEqual(sheets, [{
    name: 'Sparse', sheetId: '1', shown: true, columns: 3, rows: [
      { number: 1, cells: new Map([[3, { text: '1', formula: null }]]) },
      { number: 5, cells: new Map([[2, { text: '2', formula: null }]]) },
    ],
  }]);
});

test('a cell without r takes the next column after the previous cell, and a row without r the next row number', async () => {
  const rows = '<row><c><v>1</v></c><c><v>2</v></c></row><row><c r="C2"><v>3</v></c><c><v>4</v></c></row>'
    + '<row r="5"><c><v>5</v></c></row><row><c r="$B$6"><v>6</v></c></row>';

  assert.deepEqual(await texts(rows), { A1: '1', B1: '2', C2: '3', D2: '4', A5: '5', B6: '6' });
});

test('built-in and custom date and time formats show their date, time or both', async () => {
  const formats = [14, 164, 165, 166, 22, 20, 47, 167, 168];
  const custom = { 164: 'yyyy\\-mm\\-dd', 165: 'h:mm AM/PM', 166: 'dd/mm/yyyy hh:mm:ss', 167: 'mmm', 168: '[h]:mm' };
  const rows = styled([[45306.5, 0], [45306.5, 1], [45306.5, 2], [45306.5, 3], [45306.5, 4], [45306.5, 5], [0.5, 6], [0.0625, 7], [45306, 8], [1.75, 9]]);

  assert.deepEqual(await texts(rows, { styles: styles([0, ...formats], custom) }), {
    A1: '45306.5', B1: '2024-01-15', C1: '2024-01-15', D1: '12:00:00', E1: '2024-01-15 12:00:00', F1: '2024-01-15 12:00:00',
    G1: '12:00:00', H1: '01:30:00', I1: '2024-01-15', J1: '18:00:00',
  });
});

test('letters in quotes, brackets and escapes don\'t make a format a date', async () => {
  const custom = { 164: '"Day "0', 165: '[Red]0.00', 166: '0\\h', 167: '0.00E+00', 168: '[$-409]General' };

  assert.deepEqual(await texts(styled([[12, 1], [12, 2], [12, 3], [12, 4], [12, 5]]), { styles: styles([0, 164, 165, 166, 167, 168], custom) }), {
    A1: '12', B1: '12', C1: '12', D1: '12', E1: '12',
  });
});

test('a time rounds to the second, carrying into the next day', async () => {
  const rows = styled([[45306.999999999, 1], [0.99999999, 2], [45306.00001, 1]]);

  assert.deepEqual(await texts(rows, { styles: styles([0, 22, 21]) }), {
    A1: '2024-01-16 00:00:00', B1: '00:00:00', C1: '2024-01-15 00:00:01',
  });
});

test('serials 59, 60 and 61 in the 1900 system are 28 February, Excel\'s 29 February 1900 and 1 March', async () => {
  assert.deepEqual(await texts(styled([[1, 1], [59, 1], [60, 1], [61, 1]]), { styles: styles([0, 14]) }), {
    A1: '1900-01-01', B1: '1900-02-28', C1: '1900-02-29', D1: '1900-03-01',
  });
});

test('the 1904 date system counts from 1 January 1904', async () => {
  const rows = styled([[0, 1], [45306, 1]]);

  assert.deepEqual(await texts(rows, { styles: styles([0, 14]), properties: '<workbookPr date1904="1"/>' }), { A1: '1904-01-01', B1: '2028-01-16' });
  assert.deepEqual(await texts(rows, { styles: styles([0, 14]), properties: '<workbookPr date1904="true"/>' }), { A1: '1904-01-01', B1: '2028-01-16' });
});

test('percent formats show the value times 100 with their decimal places', async () => {
  const custom = { 164: '0.0%', 165: '#,##0.000 %', 166: '"%"0' };
  const rows = styled([[0.08, 1], [0.1, 2], [0.125, 3], [-0.5, 4], [0.125, 5]]);

  assert.deepEqual(await texts(rows, { styles: styles([0, 9, 10, 164, 165, 166], custom) }), {
    A1: '8%', B1: '10.00%', C1: '12.5%', D1: '-50.000%', E1: '0.125',
  });
});

test('a General number shows with up to 15 significant digits', async () => {
  assert.deepEqual(await texts(styled([['0.30000000000000004', 0], ['1234567890.123456789', 0], ['1E+21', 0], ['007', 0]])), {
    A1: '0.3', B1: '1234567890.12346', C1: '1e+21', D1: '7',
  });
});

test('a formula is kept with its cached value, and a formula without one shows = and its formula', async () => {
  const rows = '<row r="1"><c r="A1"><f>SUM(B1:B2)</f><v>3</v></c><c r="B1"><f>IF(A1&gt;2,"big","small")</f></c>'
    + '<c r="C1" t="str"><f>CONCAT("a","b")</f><v>ab</v></c><c r="D1"><f t="shared" si="0"/><v>4</v></c></row>';
  const { sheets: [sheet] } = await readWorkbook(workbookBytes({ sheets: [{ name: 'Sums', rows }] }));

  assert.deepEqual([...sheet.rows[0].cells.values()], [
    { text: '3', formula: 'SUM(B1:B2)' },
    { text: '=IF(A1>2,"big","small")', formula: 'IF(A1>2,"big","small")' },
    { text: 'ab', formula: 'CONCAT("a","b")' },
    { text: '4', formula: null },
  ]);
});

test('a sheet whose part isn\'t a worksheet is named and not shown', async () => {
  const bytes = workbookBytes({ sheets: [{ name: 'Data', rows: '<row r="1"><c r="A1"><v>1</v></c></row>' }, { name: 'Chart', type: 'chartsheet' }] });

  assert.deepEqual((await readWorkbook(bytes)).sheets.map(({ name, sheetId, shown }) => ({ name, sheetId, shown })), [
    { name: 'Data', sheetId: '1', shown: true },
    { name: 'Chart', sheetId: '2', shown: false },
  ]);
});

test('a strict workbook with prefixed elements reads as a transitional one does', async () => {
  const main = 'http://purl.oclc.org/ooxml/spreadsheetml/main';
  const relationships = 'http://purl.oclc.org/ooxml/officeDocument/relationships';
  const bytes = zipArchive([
    {
      name: 'xl/workbook.xml',
      data: `<x:workbook xmlns:x="${main}" xmlns:rel="${relationships}"><x:workbookPr date1904="1"/><x:sheets>`
        + '<x:sheet name="Strict" sheetId="7" rel:id="rId1"/></x:sheets></x:workbook>',
    },
    {
      name: 'xl/_rels/workbook.xml.rels',
      data: `<Relationships xmlns="${PACKAGE}"><Relationship Id="rId1" Type="${relationships}/worksheet" Target="worksheets/sheet1.xml"/>`
        + `<Relationship Id="rId2" Type="${relationships}/sharedStrings" Target="sharedStrings.xml"/>`
        + `<Relationship Id="rId3" Type="${relationships}/styles" Target="styles.xml"/></Relationships>`,
    },
    { name: 'xl/sharedStrings.xml', data: `<x:sst xmlns:x="${main}"><x:si><x:t>Strict text</x:t></x:si></x:sst>` },
    { name: 'xl/styles.xml', data: `<x:styleSheet xmlns:x="${main}"><x:cellXfs><x:xf numFmtId="0"/><x:xf numFmtId="14"/></x:cellXfs></x:styleSheet>` },
    {
      name: 'xl/worksheets/sheet1.xml',
      data: `<x:worksheet xmlns:x="${main}"><x:sheetData><x:row r="1"><x:c r="A1" t="s"><x:v>0</x:v></x:c>`
        + '<x:c r="B1" s="1"><x:v>0</x:v></x:c><x:c r="C1"><x:f>B1+1</x:f><x:v>1</x:v></x:c></x:row></x:sheetData></x:worksheet>',
    },
  ]);
  const { sheets } = await readWorkbook(bytes);

  assert.deepEqual(sheets.map(({ name, sheetId }) => [name, sheetId]), [['Strict', '7']]);
  assert.deepEqual(cellTexts(sheets[0]), { A1: 'Strict text', B1: '1904-01-01', C1: '1' });
  assert.equal(sheets[0].rows[0].cells.get(3).formula, 'B1+1');
});

test('bytes that aren\'t a zip, or a zip without xl/workbook.xml, are refused as notZip and notWorkbook', async () => {
  await assert.rejects(readWorkbook(new TextEncoder().encode('Item,Amount\n')), refuses('notZip'));
  await assert.rejects(readWorkbook(zipArchive([{ name: 'word/document.xml', data: '<document/>' }])), refuses('notWorkbook'));
});

test('a sheet without its relationship is refused as notWorkbook, and a relationship to a missing part as missing', async () => {
  const parts = workbookParts({ sheets: [{ name: 'Sheet1', rows: '' }] });
  const unrelated = parts.map((part) => (part.name.endsWith('.rels') ? { ...part, data: `<Relationships xmlns="${PACKAGE}"/>` } : part));

  await assert.rejects(readWorkbook(zipArchive(unrelated)), refuses('notWorkbook'));
  await assert.rejects(readWorkbook(zipArchive(parts.filter((part) => !part.name.includes('worksheets')))), refuses('missing'));
});

test('malformed XML in a part is refused with the XmlError\'s reason, naming the part and line', async () => {
  const parts = workbookParts({ sheets: [{ name: 'Sheet1', rows: '<row r="1">\n<c r="A1"><v>1</c></row>' }] });
  const doctype = workbookParts({ sheets: [{ name: 'Sheet1', rows: '' }] });
  doctype[0].data = '<!DOCTYPE workbook>' + doctype[0].data;

  await assert.rejects(readWorkbook(zipArchive(parts)), (error) => {
    assert.deepEqual([error.reason, error.part, error.line], ['malformed', 'xl/worksheets/sheet1.xml', 2]);
    return true;
  });
  await assert.rejects(readWorkbook(zipArchive(doctype)), refuses('doctype'));
});

test('a part whose declared size passes MAX_INFLATED is refused as tooLarge before it\'s read', async () => {
  const parts = workbookParts({ sheets: [{ name: 'Sheet1', rows: '' }] });
  const bytes = zipArchive(parts.map((part) => (part.name.includes('worksheets') ? { ...part, size: MAX_INFLATED + 1 } : part)));

  await assert.rejects(readWorkbook(bytes), refuses('tooLarge'));
});

test('columnLetters names columns from A to XFD', () => {
  assert.deepEqual([1, 26, 27, 702, 703, 16_384].map(columnLetters), ['A', 'Z', 'AA', 'ZZ', 'AAA', 'XFD']);
});

test('the recorded budget starts as two sheets with an amount per item, a date, a percent and two formulas', async () => {
  const { sheets } = await readWorkbook(recordedContent(loadFixtures('data'), 'Start the data folder', 'reports/budget.xlsx'));

  assert.deepEqual(sheets.map(({ name, sheetId, shown, columns }) => ({ name, sheetId, shown, columns })), [
    { name: 'Budget', sheetId: '1', shown: true, columns: 2 },
    { name: 'Notes', sheetId: '2', shown: true, columns: 1 },
  ]);
  const budget = cellTexts(sheets[0]);
  assert.deepEqual([budget.A1, budget.B1, budget.A5, budget.B5, budget.B9], ['Item', 'Amount', 'Marketing', '24000', '11250.5']);
  assert.deepEqual([budget.A12, budget.B12, budget.A13, budget.B13, budget.B14, budget.B15], [
    'Review date', '2024-01-15', 'Growth target', '8.00%', '274750.5', '118000',
  ]);
  assert.deepEqual([14, 15].map((number) => sheets[0].rows.find((row) => row.number === number).cells.get(2).formula), ['SUM(B2:B11)', 'MAX(B2:B11)']);
  assert.deepEqual(cellTexts(sheets[1]), { A1: 'Amounts are in euros.', A2: 'Review with finance each quarter.' });
});

test('the updated budget renames Notes to Assumptions, keeping its sheetId, and adds Q3', async () => {
  const { sheets } = await readWorkbook(recordedContent(loadFixtures('data'), 'Update the budget', 'reports/budget.xlsx'));

  assert.deepEqual(sheets.map(({ name, sheetId }) => [name, sheetId]), [['Budget', '1'], ['Assumptions', '2'], ['Q3', '3']]);
  const budget = cellTexts(sheets[0]);
  assert.deepEqual([budget.B5, budget.A12, budget.B12, budget.B13, budget.B14, budget.B15], [
    '26500', 'Pet food samples', '3200', '2024-04-15', '10.00%', '280450.5',
  ]);
  assert.equal(sheets[0].rows.find((row) => row.number === 15).cells.get(2).formula, 'SUM(B2:B12)');
  assert.equal(sheets[2].columns, 3);
  assert.deepEqual(cellTexts(sheets[2]), {
    A1: 'Month', B1: 'Claims', C1: 'Paid', A2: 'July', B2: '41', C2: '38', A3: 'August', B3: '37', C3: '35', A4: 'September', B4: '44', C4: '40',
  });
});
