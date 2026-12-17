import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { unifiedRows } from '../js/diff-model.js';
import { proseDiff, wholeSides } from '../js/prose-diff.js';
import { textPatch } from '../js/text-patch.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const book = loadFixtures('book');

const marked = (file) => file.hunks[0].lines.map((line) => `${line.kind}${line.text}${line.noNewline ? '¶' : ''}`);
const header = (file) => file.hunks[0].header;

test('equal texts make one hunk of context lines', () => {
  const file = textPatch('a\nb\n', 'a\nb\n');

  assert.deepEqual(marked(file), [' a', ' b']);
  assert.equal(header(file), '@@ -1,2 +1,2 @@');
  assert.deepEqual(file.hunks[0].lines.map((line) => [line.oldLine, line.newLine]), [[1, 1], [2, 2]]);
  assert.deepEqual({ ...file, hunks: [] }, { oldPath: null, newPath: null, oldMode: null, newMode: null, binary: false, submodule: false, hunks: [] });
});

test('an added text and a removed text start their empty side at line 0', () => {
  const added = textPatch('', 'a\nb\n');
  const removed = textPatch('one\n', '');

  assert.deepEqual(marked(added), ['+a', '+b']);
  assert.equal(header(added), '@@ -0,0 +1,2 @@');
  assert.deepEqual(marked(removed), ['-one']);
  assert.equal(header(removed), '@@ -1 +0,0 @@');
});

test('an edit in the middle removes and adds only the lines it changes', () => {
  const file = textPatch('a\nb\nc\nd\n', 'a\nB\nc\nd\ne\n');

  assert.deepEqual(marked(file), [' a', '-b', '+B', ' c', ' d', '+e']);
  assert.equal(header(file), '@@ -1,4 +1,5 @@');
  assert.deepEqual(file.hunks[0].lines.map((line) => [line.oldLine, line.newLine]), [[1, 1], [2, null], [null, 2], [3, 3], [4, 4], [null, 5]]);
});

test('a text without a final line break marks its last line, as git does', () => {
  assert.deepEqual(marked(textPatch('a\nb', 'a\nb')), [' a', ' b¶']);
  assert.deepEqual(marked(textPatch('a\nb', 'a\nb\n')), [' a', '-b¶', '+b']);
  assert.deepEqual(marked(textPatch('a\nb\n', 'a\nc')), [' a', '-b', '+c¶']);
});

test('CRLF line ends split as LF ones, without their carriage returns', () => {
  assert.deepEqual(marked(textPatch('a\r\nb\r\n', 'a\nb\r\nc\r\n')), [' a', ' b', '+c']);
});

test('two empty texts make a patch without hunks', () => {
  assert.deepEqual(textPatch('', '').hunks, []);
});

test('a text patch reads as a recorded patch does', () => {
  const file = textPatch('# Title\n\nThe town was small.\n', '# Title\n\nThe town was tiny.\n');

  assert.deepEqual(proseDiff(file, 'markdown').items.map((item) => item.kind), ['unchanged', 'changed']);
  assert.deepEqual(unifiedRows(file).filter((row) => row.type === 'line').map((row) => row.ranges), [[], [], [[13, 18]], [[13, 17]]]);
});

for (const path of ['chapters/01-arrival.md', 'notes.txt']) {
  test(`${path} in the book set: a text patch of its sides gives the same sides, with no more changed lines than git's`, () => {
    const recorded = findPatch(parsePatch(recordedDiff(book, 'Tighten the opening chapter', path, { full: true }).diff), path);
    const sides = wholeSides(recorded);
    const file = textPatch(sides.old.text, sides.new.text);
    const changed = (patch) => patch.hunks[0].lines.filter((line) => line.kind !== ' ').length;

    assert.deepEqual([wholeSides(file).old.text, wholeSides(file).new.text], [sides.old.text, sides.new.text]);
    assert.ok(changed(file) <= changed(recorded), `${changed(file)} changed lines, git's ${changed(recorded)}`);
  });
}
