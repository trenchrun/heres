import { test } from 'node:test';
import assert from 'node:assert/strict';
import { MAX_CELLS, readWorkbook, WorkbookError } from '../js/workbook.js';
import { zipArchive } from './helpers.js';

const MAIN = 'http://schemas.openxmlformats.org/spreadsheetml/2006/main';
const RELATIONSHIPS = 'http://schemas.openxmlformats.org/officeDocument/2006/relationships';
const COLUMNS = ['A', 'B', 'C', 'D', 'E'];
const STRINGS = ['Paid', 'Pending', 'Declined', 'Dog', 'Cat', 'Rabbit'];

function generated(cells) {
  const rows = [];
  for (let number = 1; number <= Math.ceil(cells / COLUMNS.length); number++) {
    const count = Math.min(COLUMNS.length, cells - (number - 1) * COLUMNS.length);
    const row = COLUMNS.slice(0, count).map((letter, index) => (index % 2 === 0
      ? `<c r="${letter}${number}" t="s"><v>${(number + index) % STRINGS.length}</v></c>`
      : `<c r="${letter}${number}" s="1"><v>${(number * 7.25 + index).toFixed(2)}</v></c>`));
    rows.push(`<row r="${number}" spans="1:5">${row.join('')}</row>`);
  }
  return zipArchive([
    {
      name: 'xl/workbook.xml',
      data: `<workbook xmlns="${MAIN}" xmlns:r="${RELATIONSHIPS}"><sheets><sheet name="Claims" sheetId="1" r:id="rId1"/></sheets></workbook>`,
    },
    {
      name: 'xl/_rels/workbook.xml.rels',
      data: '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        + `<Relationship Id="rId1" Type="${RELATIONSHIPS}/worksheet" Target="worksheets/sheet1.xml"/></Relationships>`,
    },
    { name: 'xl/sharedStrings.xml', data: `<sst xmlns="${MAIN}">${STRINGS.map((text) => `<si><t>${text}</t></si>`).join('')}</sst>` },
    { name: 'xl/styles.xml', data: `<styleSheet xmlns="${MAIN}"><cellXfs><xf numFmtId="0"/><xf numFmtId="2"/></cellXfs></styleSheet>` },
    { name: 'xl/worksheets/sheet1.xml', data: `<worksheet xmlns="${MAIN}"><sheetData>${rows.join('')}</sheetData></worksheet>` },
  ]);
}

const atLimit = generated(MAX_CELLS);
let read = null;

test('readWorkbook reads a workbook of MAX_CELLS cells in under 1,000 ms', async () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  await readWorkbook(atLimit);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    read = await readWorkbook(atLimit);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 1000, `took ${fastest.toFixed(0)} ms`);
});

test('the workbook at the limit holds 40,000 rows of 5 cells, and one more cell is refused as tooManyCells', async () => {
  const { sheets: [sheet] } = read ?? await readWorkbook(atLimit);

  assert.equal(sheet.rows.length, 40_000);
  assert.equal(sheet.rows.reduce((total, row) => total + row.cells.size, 0), MAX_CELLS);
  assert.deepEqual(sheet.rows[0].cells.get(1), { text: 'Pending', formula: null });
  await assert.rejects(readWorkbook(generated(MAX_CELLS + 1)), (error) => error instanceof WorkbookError && error.reason === 'tooManyCells');
});
