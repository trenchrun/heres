import { test } from 'node:test';
import assert from 'node:assert/strict';
import { diffTokens, pairLines, tokenize } from '../js/word-diff.js';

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
