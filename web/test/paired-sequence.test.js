import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pairedSequence } from '../js/paired-sequence.js';

const never = () => false;
const byLetter = (oldKeys, newKeys) => (a, b) => oldKeys[a][0] === newKeys[b][0];
const sequence = (oldKeys, newKeys, alike = byLetter(oldKeys, newKeys)) => pairedSequence(oldKeys, newKeys, alike);

test('equal sequences keep every item', () => {
  assert.deepEqual(sequence(['a', 'b', 'c'], ['a', 'b', 'c']), [[0, 0], [1, 1], [2, 2]]);
});

test('an inserted item is added and a deleted one removed, in place', () => {
  assert.deepEqual(sequence(['a', 'c'], ['a', 'x', 'c']), [[0, 0], [null, 1], [1, 2]]);
  assert.deepEqual(sequence(['a', 'b', 'c'], ['a', 'c']), [[0, 0], [1, null], [2, 1]]);
});

test('a moved item the edit script doesn\'t keep is removed in its old place and added in its new one', () => {
  assert.deepEqual(sequence(['a', 'b', 'c'], ['b', 'c', 'a'], never), [[0, null], [1, 0], [2, 1], [null, 2]]);
});

test('between kept items, each removed item pairs with the first alike added one after the last pair', () => {
  const result = sequence(['k', 'p', 'b', 'c', 'z'], ['k', 'b2', 'x', 'c2', 'z']);

  assert.deepEqual(result, [[0, 0], [2, 1], [3, 3], [1, null], [null, 2], [4, 4]]);
});

test('an added item before the last pair can\'t pair with a later removed item', () => {
  assert.deepEqual(sequence(['b', 'a'], ['a2', 'b2']), [[0, 1], [1, null], [null, 0]]);
});

test('within a stretch, pairs come first, then removed, then added items, each in order', () => {
  const result = sequence(['k', 'r1', 'b', 'r2', 'k2'], ['k', 'n1', 'b2', 'n2', 'k2']);

  assert.deepEqual(result, [[0, 0], [2, 2], [1, null], [3, null], [null, 1], [null, 3], [4, 4]]);
});

test('a stretch stops comparing after as many failures as it has items, leaving the rest unpaired', () => {
  const calls = [];
  const alike = (a, b) => {
    calls.push([a, b]);
    return a === 2 && b === 0;
  };

  const result = pairedSequence(['x', 'y', 'z'], ['u', 'v', 'w'], alike);

  assert.equal(calls.length, 6);
  assert.deepEqual(result, [[0, null], [1, null], [2, null], [null, 0], [null, 1], [null, 2]]);
});

test('empty sides give the other side\'s items, and two empty sides nothing', () => {
  assert.deepEqual(sequence([], ['a', 'b']), [[null, 0], [null, 1]]);
  assert.deepEqual(sequence(['a', 'b'], []), [[0, null], [1, null]]);
  assert.deepEqual(sequence([], []), []);
});
