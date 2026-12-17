import { test } from 'node:test';
import assert from 'node:assert/strict';
import { diffTokens, editScript, editSegments, MIN_SIMILARITY, pairLines, tokenize } from '../js/word-diff.js';

const hunk = (...lines) => ({ lines: lines.map((line) => ({ kind: line[0], text: line.slice(1) })) });

test('tokenize splits words, whitespace runs and single punctuation characters, keeping naïve whole', () => {
  assert.deepEqual(tokenize('naïve  snake_case2,(ok)'), ['naïve', '  ', 'snake_case2', ',', '(', 'ok', ')']);
});

test('tokenize keeps a combining mark in its word', () => {
  assert.deepEqual(tokenize('naïve x'), ['naïve', ' ', 'x']);
});

test('tokenize keeps a character outside the basic plane as one token', () => {
  assert.deepEqual(tokenize('a☕😀b'), ['a', '☕', '😀', 'b']);
});

test('diffTokens marks only the changed word of each line', () => {
  const { old, new: added } = diffTokens('let total = a + b', 'let total = a + c');

  assert.deepEqual({ old, new: added }, { old: [[16, 17]], new: [[16, 17]] });
});

test('diffTokens merges adjacent changed tokens into one range', () => {
  const { old, new: added } = diffTokens('call(a, b)', 'call(xy)');

  assert.deepEqual({ old, new: added }, { old: [[5, 9]], new: [[5, 7]] });
});

test('diffTokens marks inserted leading whitespace', () => {
  const { old, new: added } = diffTokens('line 16', '    line 16');

  assert.deepEqual({ old, new: added }, { old: [], new: [[0, 4]] });
});

test('diffTokens gives twice the unchanged characters over both lengths as the similarity', () => {
  assert.equal(diffTokens('abc def', 'abc xyz').similarity, 8 / 14);
});

test('diffTokens gives unrelated lines a similarity below 0.4', () => {
  assert.ok(diffTokens('return value;', 'import os').similarity < 0.4);
});

test('pairLines pairs a change block\'s removed and added lines index by index and leaves the extra lines unpaired', () => {
  const pairs = pairLines(hunk(' ctx', '-one', '-two', '-three', '+one!', '+two!', ' ctx'));

  assert.deepEqual(
    [...pairs].map(([index, { pair }]) => [index, pair]),
    [
      [1, 4],
      [4, 1],
      [2, 5],
      [5, 2],
    ],
  );
});

test('pairLines gives each paired line its word ranges', () => {
  const pairs = pairLines(hunk('-let total = a + b', '+let total = a + c'));

  assert.deepEqual([pairs.get(0), pairs.get(1)], [
    { pair: 1, ranges: [[16, 17]] },
    { pair: 0, ranges: [[16, 17]] },
  ]);
});

test('pairLines does not pair lines of different change blocks', () => {
  assert.equal(pairLines(hunk('+added', ' ctx', '-removed', ' ctx', '+added')).size, 0);
});

test('pairLines gives no ranges to a pair below 0.4 similarity', () => {
  const pairs = pairLines(hunk('-return value;', '+import os'));

  assert.deepEqual([pairs.get(0).ranges, pairs.get(1).ranges], [[], []]);
});

test('pairLines gives no ranges to a pair with a line over 1,000 characters', () => {
  const pairs = pairLines(hunk(`-${'a '.repeat(500)}x`, `+${'a '.repeat(500)}y`));

  assert.deepEqual([pairs.get(0).ranges, pairs.get(1).ranges], [[], []]);
});

test('pairLines gives ranges to a pair of 1,000-character lines', () => {
  const pairs = pairLines(hunk(`-${'a '.repeat(499)}xy`, `+${'a '.repeat(499)}zy`));

  assert.deepEqual(pairs.get(0).ranges, [[998, 1000]]);
});

test('pairLines gives no ranges in a change block over 200 lines', () => {
  const removed = Array.from({ length: 101 }, (_, index) => `-value ${index}`);
  const added = Array.from({ length: 100 }, (_, index) => `+value ${index}!`);

  assert.deepEqual(pairLines(hunk(...removed, ...added)).get(101).ranges, []);
});

test('pairLines gives ranges in a change block of 200 lines', () => {
  const removed = Array.from({ length: 100 }, (_, index) => `-value ${index}`);
  const added = Array.from({ length: 100 }, (_, index) => `+value ${index}!`);

  assert.deepEqual(pairLines(hunk(...removed, ...added)).get(100).ranges, [[7, 8]]);
});

const joined = (text, segments, side) => segments.map((segment) => (segment[side] ? text.slice(...segment[side]) : '')).join('');

test('editSegments gives equal, deleted and inserted segments in order, a deletion before its insertion', () => {
  assert.deepEqual(editSegments('the grey houses', 'the slate houses'), [
    { op: 'equal', old: [0, 4], new: [0, 4] },
    { op: 'delete', old: [4, 8] },
    { op: 'insert', new: [4, 9] },
    { op: 'equal', old: [8, 15], new: [9, 16] },
  ]);
});

test('editSegments merges adjacent changed tokens and gives a lone insertion or deletion', () => {
  assert.deepEqual(editSegments('a b', 'a new b'), [
    { op: 'equal', old: [0, 2], new: [0, 2] },
    { op: 'insert', new: [2, 6] },
    { op: 'equal', old: [2, 3], new: [6, 7] },
  ]);
  assert.deepEqual(editSegments('one two three', 'one'), [
    { op: 'equal', old: [0, 3], new: [0, 3] },
    { op: 'delete', old: [3, 13] },
  ]);
});

test('editSegments of equal texts is one equal segment, and of empty texts none', () => {
  assert.deepEqual(editSegments('same', 'same'), [{ op: 'equal', old: [0, 4], new: [0, 4] }]);
  assert.deepEqual(editSegments('', ''), []);
});

test('editSegments\' segments join back to each side\'s text', () => {
  const pairs = [
    ['The town was smaller than her mother had described it, a row of grey houses', 'The town was smaller than her mother had promised, a row of slate-grey houses'],
    ['call(a, b)', 'call(xy)'],
    ['', 'added'],
    ['removed', ''],
    ['naïve ☕ text', 'naïve 😀 texts'],
  ];
  for (const [oldText, newText] of pairs) {
    const segments = editSegments(oldText, newText);
    assert.equal(joined(oldText, segments, 'old'), oldText);
    assert.equal(joined(newText, segments, 'new'), newText);
    assert.ok(segments.every((segment, index) => index === 0 || segment.op !== segments[index - 1].op), 'no two adjacent segments share an op');
  }
});

test('MIN_SIMILARITY is the share pairLines needs to highlight a pair', () => {
  assert.equal(MIN_SIMILARITY, 0.4);
});

const flagged = (script) => ({ removed: [...script.removed], added: [...script.added] });

test('editScript flags the strings a shortest edit script removes and adds, comparing whole items', () => {
  const script = editScript(['C-1001', 'C-1002', 'C-1003', 'C-1004'], ['C-1001', 'C-1003', 'C-1003b', 'C-1004', 'C-1005']);

  assert.deepEqual(flagged(script), { removed: [0, 1, 0, 0], added: [0, 0, 1, 0, 1] });
});

test('editScript of equal or empty arrays flags nothing, and of one empty side flags the other whole', () => {
  assert.deepEqual(flagged(editScript(['a', 'b'], ['a', 'b'])), { removed: [0, 0], added: [0, 0] });
  assert.deepEqual(flagged(editScript([], [])), { removed: [], added: [] });
  assert.deepEqual(flagged(editScript([], ['a', 'b'])), { removed: [], added: [1, 1] });
  assert.deepEqual(flagged(editScript(['a'], [])), { removed: [1], added: [] });
});

test('editScript compares numbers and tokens alike', () => {
  assert.deepEqual(flagged(editScript([1, 2, 3], [1, 3, 4])), { removed: [0, 1, 0], added: [0, 0, 1] });
  assert.deepEqual(flagged(editScript(tokenize('the grey houses'), tokenize('the slate houses'))), { removed: [0, 0, 1, 0, 0], added: [0, 0, 1, 0, 0] });
});

test('editScript gives null when the script needs more than maxEdits edits, and the script at exactly maxEdits', () => {
  const [a, b] = [['a', 'b', 'c', 'd'], ['a', 'x', 'c', 'y']];

  assert.deepEqual(flagged(editScript(a, b, 4)), { removed: [0, 1, 0, 1], added: [0, 1, 0, 1] });
  assert.equal(editScript(a, b, 3), null);
  assert.deepEqual(flagged(editScript(a, a, 0)), { removed: [0, 0, 0, 0], added: [0, 0, 0, 0] });
});
