import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { csvDiff, foldRows } from '../js/table-diff.js';

const MIB = 1024 * 1024;
const SPECIES = ['Dog', 'Cat', 'Rabbit'];
const STATUSES = ['Paid', 'Pending', 'Denied'];
const REGIONS = ['North', 'South', 'East', 'West'];
const record = (index, amount) => [
  `C-${100000 + index}`, `Pet ${index}`, SPECIES[index % 3], REGIONS[index % 4], amount, `2024-${String(1 + (index % 12)).padStart(2, '0')}-15`,
  STATUSES[index % 3], `"Vet ${index % 97}, Clinic"`,
].join(',');
const lines = [' Claim,Pet,Species,Region,Amount,Date,Status,Vet'];
let size = lines[0].length;
for (let index = 0; size < 4 * MIB; index++) {
  const amount = (100 + (index % 900) * 1.25).toFixed(2);
  const changed = index % 100 === 50 ? [`-${record(index, amount)}`, `+${record(index, `${amount}5`)}`] : [` ${record(index, amount)}`];
  lines.push(...changed);
  size += changed.reduce((total, line) => total + line.length, 0);
}
const oldCount = lines.filter((line) => line[0] !== '+').length;
const newCount = lines.filter((line) => line[0] !== '-').length;
const text = ['diff --git a/claims.csv b/claims.csv', '--- a/claims.csv', '+++ b/claims.csv', `@@ -1,${oldCount} +1,${newCount} @@`, ...lines, ''].join('\n');
const [file] = parsePatch(text);

test('csvDiff and foldRows merge a 4 MiB CSV in under 500 ms', () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  foldRows(csvDiff(file, 'claims.csv').table.items);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    foldRows(csvDiff(file, 'claims.csv').table.items);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 500, `took ${fastest.toFixed(0)} ms`);
});

test('the 4 MiB CSV has about 50,000 records of 8 columns, one in 100 changed, with folds between the changes', () => {
  const { table } = csvDiff(file, 'claims.csv');
  const changed = table.items.filter((item) => item.kind === 'changed');
  const folded = foldRows(table.items);

  assert.ok(size >= 4 * MIB && table.items.length > 45_000, `${size} bytes, ${table.items.length} records`);
  assert.equal(table.columns.length, 8);
  assert.equal(changed.length, Math.ceil((table.items.length - 50) / 100));
  assert.ok(folded.filter((item) => item.kind === 'fold').length >= changed.length, 'a fold between each two changes');
});
