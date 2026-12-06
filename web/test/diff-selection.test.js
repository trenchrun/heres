import { test } from 'node:test';
import assert from 'node:assert/strict';
import { lineRange, selectedLines, targetPositions } from '../js/diff-selection.js';

const line = (kind, text, oldLine, newLine) => ({ kind, text, oldLine, newLine, noNewline: false });

const file = {
  hunks: [
    {
      header: '@@ -3,4 +3,4 @@',
      lines: [line(' ', 'keep', 3, 3), line('-', 'old a', 4, null), line('-', 'old b', 5, null), line('+', 'new a', null, 4), line('+', 'new b', null, 5), line(' ', 'tail', 6, 6)],
    },
    {
      header: '@@ -20,2 +20,3 @@',
      lines: [line(' ', 'second', 20, 20), line('+', 'added', null, 21), line(' ', 'end', 21, 22)],
    },
  ],
};

const longFile = (count) => ({
  hunks: [{ header: `@@ -0,0 +1,${count} @@`, lines: Array.from({ length: count }, (_, index) => line('+', `line ${index + 1}`, null, index + 1)) }],
});
const positionsOf = (count) => Array.from({ length: count }, (_, index) => ({ hunk: 0, index }));

test('selectedLines reports a context, a removed and an added line with their kind, numbers and text', () => {
  const { lines } = selectedLines(file, [
    { hunk: 0, index: 0 },
    { hunk: 0, index: 1 },
    { hunk: 0, index: 3 },
  ]);

  assert.deepEqual(lines, [
    { kind: ' ', old: 3, new: 3, text: 'keep' },
    { kind: '-', old: 4, new: null, text: 'old a' },
    { kind: '+', old: null, new: 4, text: 'new a' },
  ]);
});

test('selectedLines reports unified positions across hunks, one line each', () => {
  const positions = [2, 3, 4, 5].map((index) => ({ hunk: 0, index })).concat([{ hunk: 1, index: 0 }]);

  const { lines } = selectedLines(file, positions);

  assert.deepEqual(
    lines.map((entry) => entry.text),
    ['old b', 'new a', 'new b', 'tail', 'second'],
  );
});

test('selectedLines keeps a context line once when a split layout selects it on both sides', () => {
  // the left side's rows come first in the document, then the right side's
  const left = [0, 1, 2, 5].map((index) => ({ hunk: 0, index }));
  const right = [0, 3, 4, 5].map((index) => ({ hunk: 0, index }));

  const { lines } = selectedLines(file, [...left, ...right]);

  assert.deepEqual(
    lines.map((entry) => entry.text),
    ['keep', 'old a', 'old b', 'new a', 'new b', 'tail'],
  );
});

test('selectedLines returns lines in file order whatever the order of the positions', () => {
  const { lines } = selectedLines(file, [
    { hunk: 1, index: 2 },
    { hunk: 0, index: 4 },
    { hunk: 1, index: 0 },
    { hunk: 0, index: 1 },
  ]);

  assert.deepEqual(
    lines.map((entry) => entry.text),
    ['old a', 'new b', 'second', 'end'],
  );
});

test('selectedLines keeps the first 400 of 401 lines and marks the report truncated', () => {
  const { lines, truncated } = selectedLines(longFile(401), positionsOf(401).reverse());

  assert.deepEqual({ count: lines.length, first: lines[0].new, last: lines.at(-1).new, truncated }, { count: 400, first: 1, last: 400, truncated: true });
});

test('selectedLines does not mark exactly 400 lines truncated', () => {
  const { lines, truncated } = selectedLines(longFile(400), positionsOf(400));

  assert.deepEqual({ count: lines.length, truncated }, { count: 400, truncated: false });
});

test('selectedLines returns no lines for no positions', () => {
  assert.deepEqual(selectedLines(file, []), { lines: [], truncated: false });
});

test('selectedLines rejects a position outside the file, naming it', () => {
  assert.throws(() => selectedLines(file, [{ hunk: 1, index: 3 }]), /hunk 1, line 3/);
});

test('targetPositions finds new lines 3–5 as the context and added lines, skipping the removed lines between', () => {
  assert.deepEqual(targetPositions(file, { side: 'new', start: 3, end: 5 }), {
    positions: [
      { hunk: 0, index: 0 },
      { hunk: 0, index: 3 },
      { hunk: 0, index: 4 },
    ],
    shown: 'all',
  });
});

test('targetPositions finds old lines 4–5 as the removed lines', () => {
  assert.deepEqual(targetPositions(file, { side: 'old', start: 4, end: 5 }), {
    positions: [
      { hunk: 0, index: 1 },
      { hunk: 0, index: 2 },
    ],
    shown: 'all',
  });
});

test('targetPositions finds the shown lines of a target spanning two hunks and the gap between, as some', () => {
  assert.deepEqual(targetPositions(file, { side: 'new', start: 5, end: 21 }), {
    positions: [
      { hunk: 0, index: 4 },
      { hunk: 0, index: 5 },
      { hunk: 1, index: 0 },
      { hunk: 1, index: 1 },
    ],
    shown: 'some',
  });
});

test('targetPositions finds nothing for lines between the hunks', () => {
  assert.deepEqual(targetPositions(file, { side: 'new', start: 8, end: 12 }), { positions: [], shown: 'none' });
});

test('targetPositions finds a single old line in the second hunk', () => {
  assert.deepEqual(targetPositions(file, { side: 'old', start: 20, end: 20 }), { positions: [{ hunk: 1, index: 0 }], shown: 'all' });
});

test('targetPositions finds nothing in a file without hunks', () => {
  assert.deepEqual(targetPositions({ hunks: [] }, { side: 'new', start: 1, end: 3 }), { positions: [], shown: 'none' });
});

test('selectedLines on a target\'s positions lists exactly the target\'s lines', () => {
  const { positions } = targetPositions(file, { side: 'new', start: 3, end: 5 });

  assert.deepEqual(selectedLines(file, positions).lines, [
    { kind: ' ', old: 3, new: 3, text: 'keep' },
    { kind: '+', old: null, new: 4, text: 'new a' },
    { kind: '+', old: null, new: 5, text: 'new b' },
  ]);
});

const reported = (...positions) => selectedLines(file, positions.map(([hunk, index]) => ({ hunk, index }))).lines;

test('lineRange names the new side for removed and added lines in the unified layout, skipping the removed numbers', () => {
  assert.deepEqual(lineRange(reported([0, 1], [0, 2], [0, 3], [0, 4]), null), { side: 'new', start: 4, end: 5 });
});

test('lineRange names the old side for only removed lines', () => {
  assert.deepEqual(lineRange(reported([0, 1], [0, 2]), null), { side: 'old', start: 4, end: 5 });
});

test('lineRange names the split layout\'s old column for a context and a removed line', () => {
  assert.deepEqual(lineRange(reported([0, 0], [0, 1]), 'old'), { side: 'old', start: 3, end: 4 });
});

test('lineRange spans lines across two hunks from the first number to the last', () => {
  assert.deepEqual(lineRange(reported([0, 5], [1, 0], [1, 1]), null), { side: 'new', start: 6, end: 21 });
});

test('lineRange names nothing for no lines', () => {
  assert.equal(lineRange([], null), null);
});
