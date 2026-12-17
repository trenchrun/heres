import { test } from 'node:test';
import assert from 'node:assert/strict';
import { foldCells, notebookDiff } from '../js/notebook-diff.js';
import { textPatch } from '../js/text-patch.js';

const MIB = 1024 * 1024;
const CELLS = 300;
const IMAGES = 40;
const IMAGE_SIZE = 200 * 1024;
const CHANGED = new Map([[12, 'source'], [80, 'markdown'], [151, 'image'], [222, 'source'], [293, 'stream']]);

function base64Image(seed) {
  const bytes = Buffer.alloc((IMAGE_SIZE / 4) * 3);
  let state = seed;
  for (let index = 0; index < bytes.length; index++) {
    state = (Math.imul(state, 1103515245) + 12345) >>> 0;
    bytes[index] = state >>> 24;
  }
  return bytes.toString('base64');
}

const lines = (count, line) => Array.from({ length: count }, (_, index) => `${line(index)}\n`);

function notebook(changed) {
  const cells = Array.from({ length: CELLS }, (_, index) => {
    const edit = changed ? CHANGED.get(index) : undefined;
    if (index % 10 === 0) {
      const words = edit === 'markdown' ? 'the cover each plan gives' : 'what each plan covers';
      const source = lines(40, (line) => `Section ${index}, note ${line}: ${words}, per species and region.`);
      return { cell_type: 'markdown', id: `cell-${index}`, metadata: {}, source };
    }
    const text = lines(110, (line) => `claim ${index}-${line}: amount ${(index * line) % 997}.50 EUR paid`);
    const outputs = [{ name: 'stdout', output_type: 'stream', text }];
    if (edit === 'stream') outputs[0].text[7] = `claim ${index}-7: amount rejected\n`;
    if (index % 6 === 1 && index < 6 * IMAGES) {
      const data = base64Image(edit === 'image' ? index + 1000 : index);
      outputs.push({ data: { 'image/png': `${data}\n`, 'text/plain': ['<Figure size 640x400 with 1 Axes>'] }, metadata: {}, output_type: 'display_data' });
    }
    const source = lines(40, (line) => `totals_${index}_${line} = claims[claims["Region"] == "r${line}"]["Amount"].sum()`);
    if (edit === 'source') source[3] = `totals_${index}_3 = claims["Amount"].mean()\n`;
    return { cell_type: 'code', execution_count: index + 1, id: `cell-${index}`, metadata: {}, outputs, source };
  });
  const metadata = { kernelspec: { display_name: 'Python 3', language: 'python', name: 'python3' }, language_info: { name: 'python' } };
  return `${JSON.stringify({ cells, metadata, nbformat: 4, nbformat_minor: 5 }, null, 1)}\n`;
}

const [before, after] = [notebook(false), notebook(true)];
const file = { ...textPatch(before, after), oldPath: 'claims.ipynb', newPath: 'claims.ipynb' };

test('notebookDiff and foldCells merge a 10 MiB notebook in under 500 ms', () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  foldCells(notebookDiff(file).items);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    foldCells(notebookDiff(file).items);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 500, `took ${fastest.toFixed(0)} ms`);
});

test('the generated notebook is about 10 MiB, with 300 cells, 40 images and five changed', () => {
  const result = notebookDiff(file);
  const images = result.items.filter((item) => (item.cell ?? item.new).outputs.some((output) => output.kind === 'image'));

  assert.ok(after.length >= 10 * MIB && after.length < 11 * MIB, `${(after.length / MIB).toFixed(2)} MiB`);
  assert.equal(result.items.length, CELLS);
  assert.equal(images.length, IMAGES);
  assert.deepEqual(result.items.flatMap((item, index) => (item.kind === 'changed' ? [index] : [])), [...CHANGED.keys()]);
});
