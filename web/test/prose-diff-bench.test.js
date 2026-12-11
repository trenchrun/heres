import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parsePatch } from '../js/diff-parse.js';
import { foldItems, proseDiff } from '../js/prose-diff.js';

const MIB = 1024 * 1024;
const lines = [];
let size = 0;
const add = (line) => {
  lines.push(line);
  size += line.length + 1;
};
for (let index = 0; size < MIB; index++) {
  if (index % 20 === 0) add(` ## Section ${index / 20}`);
  else if (index % 7 === 0) add(` - item ${index} with a [link](https://example.com/${index}) and \`code\``);
  else if (index % 50 === 25) {
    add(`-Paragraph ${index}: the harbour woke before the town did, and boats knocked against the pier,`);
    add(`-while somewhere a radio was playing a song Ada only *half* remembered.`);
    add(`+Paragraph ${index}: the harbour woke long before the town did, and boats knocked against the old pier,`);
    add(`+while somewhere a radio was playing a song Ada only **half** remembered.`);
  } else {
    add(` Paragraph ${index}: the harbour woke before the town did, and boats knocked against the pier,`);
    add(` while somewhere a radio was playing a song Ada only *half* remembered.`);
  }
  add(' ');
}
const oldCount = lines.filter((line) => line[0] !== '+').length;
const newCount = lines.filter((line) => line[0] !== '-').length;
const text = ['diff --git a/book.md b/book.md', '--- a/book.md', '+++ b/book.md', `@@ -1,${oldCount} +1,${newCount} @@`, ...lines, ''].join('\n');
const [file] = parsePatch(text);

test('proseDiff and foldItems merge a 1 MiB Markdown document in under 300 ms', () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  foldItems(proseDiff(file, 'markdown').items);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    foldItems(proseDiff(file, 'markdown').items);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 300, `took ${fastest.toFixed(0)} ms`);
});

test('the 1 MiB document has a changed paragraph every 50 paragraphs, with folds between them', () => {
  const folded = foldItems(proseDiff(file, 'markdown').items);
  const changed = folded.filter((item) => item.kind === 'changed');

  assert.ok(size >= MIB && changed.length > 100, `${size} bytes, ${changed.length} changed paragraphs`);
  assert.ok(folded.filter((item) => item.kind === 'fold').length >= changed.length, 'a fold between each two changes');
});
