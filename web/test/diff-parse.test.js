import { test } from 'node:test';
import assert from 'node:assert/strict';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { loadFixtures, recordedDiff } from './helpers.js';

const scripted = loadFixtures();
const patchOf = (subject, path) => parsePatch(recordedDiff(scripted, subject, path).diff);

const lineSummary = ({ kind, text, oldLine, newLine }) => ({ kind, text, oldLine, newLine });
const modified = (...hunkLines) =>
  ['diff --git a/f.txt b/f.txt', 'index a1b2c3d..e5f6a7b 100644', '--- a/f.txt', '+++ b/f.txt', ...hunkLines, ''].join('\n');

test('parsePatch reads the hunks of "Edit main" with their ranges and section names', () => {
  const [file] = patchOf('Edit main', 'src/app/main.txt');

  assert.deepEqual(
    file.hunks.map(({ header, oldStart, oldCount, newStart, newCount }) => ({ header, oldStart, oldCount, newStart, newCount })),
    [
      { header: '@@ -1,6 +1,6 @@', oldStart: 1, oldCount: 6, newStart: 1, newCount: 6 },
      { header: '@@ -13,7 +13,7 @@ line 12', oldStart: 13, oldCount: 7, newStart: 13, newCount: 7 },
    ],
  );
});

test('parsePatch numbers context lines on both sides and changed lines on their own side', () => {
  const [file] = patchOf('Edit main', 'src/app/main.txt');

  assert.deepEqual(file.hunks[1].lines.slice(2, 6).map(lineSummary), [
    { kind: ' ', text: 'line 15', oldLine: 15, newLine: 15 },
    { kind: '-', text: 'line 16', oldLine: 16, newLine: null },
    { kind: '+', text: '    line 16', oldLine: null, newLine: 16 },
    { kind: ' ', text: 'line 17', oldLine: 17, newLine: 17 },
  ]);
});

test('parsePatch reads a rename\'s old and new paths and its hunk', () => {
  const [file] = patchOf('Rename util', 'src/helpers.txt');

  assert.deepEqual(
    { oldPath: file.oldPath, newPath: file.newPath, hunks: file.hunks.length },
    { oldPath: 'src/util.txt', newPath: 'src/helpers.txt', hunks: 1 },
  );
});

test('parsePatch marks a binary file and gives it no hunks', () => {
  const [file] = patchOf('Binary and LFS', 'assets/logo.png');

  assert.deepEqual({ binary: file.binary, hunks: file.hunks }, { binary: true, hunks: [] });
});

test('parsePatch reads a mode change with its modes and no hunks', () => {
  const [file] = patchOf('Make script executable', 'README.md');

  assert.deepEqual({ oldMode: file.oldMode, newMode: file.newMode, hunks: file.hunks }, { oldMode: '100644', newMode: '100755', hunks: [] });
});

test('parsePatch reads an added file with no old path or mode', () => {
  const [{ oldPath, newPath, oldMode, newMode }] = patchOf('Initial commit', 'README.md');

  assert.deepEqual({ oldPath, newPath, oldMode, newMode }, { oldPath: null, newPath: 'README.md', oldMode: null, newMode: '100644' });
});

test('parsePatch reads a deleted file with no new path or mode', () => {
  const [{ oldPath, newPath, oldMode, newMode }] = patchOf('Delete docs', 'docs/a.md');

  assert.deepEqual({ oldPath, newPath, oldMode, newMode }, { oldPath: 'docs/a.md', newPath: null, oldMode: '100644', newMode: null });
});

test('parsePatch reads the unchanged mode of a modified file from its index line', () => {
  const [{ oldMode, newMode }] = patchOf('Edit main', 'src/app/main.txt');

  assert.deepEqual({ oldMode, newMode }, { oldMode: '100644', newMode: '100644' });
});

test('parsePatch reads all 4,000 added lines of "Large file"', () => {
  const [file] = patchOf('Large file', 'big.txt');
  const { lines } = file.hunks[0];

  assert.deepEqual(
    { count: lines.length, last: lineSummary(lines.at(-1)) },
    { count: 4000, last: { kind: '+', text: 'Line 4000', oldLine: null, newLine: 4000 } },
  );
});

test('parsePatch reads a non-ASCII path', () => {
  const [file] = patchOf('Café ☕', 'données/naïve.txt');

  assert.equal(file.newPath, 'données/naïve.txt');
});

test('findPatch picks the copy from a patch that also holds its source', () => {
  const files = patchOf('Copy main', 'src/app/copy.txt');

  const copy = findPatch(files, 'src/app/copy.txt');

  assert.deepEqual(
    { files: files.length, oldPath: copy.oldPath, newPath: copy.newPath, hunks: copy.hunks.length },
    { files: 2, oldPath: 'src/app/main.txt', newPath: 'src/app/copy.txt', hunks: 0 },
  );
});

test('findPatch picks a deleted file by its old path', () => {
  const files = patchOf('Delete docs', 'docs/a.md');

  assert.equal(findPatch(files, 'docs/a.md'), files[0]);
});

test('findPatch returns null for a path the patch does not hold', () => {
  assert.equal(findPatch(patchOf('Edit main', 'src/app/main.txt'), 'src/util.txt'), null);
});

test('parsePatch sets noNewline on the line before "\\ No newline at end of file"', () => {
  const [{ hunks }] = parsePatch(modified('@@ -1 +1 @@', '-old', '\\ No newline at end of file', '+new'));

  assert.deepEqual(
    hunks[0].lines.map(({ text: line, noNewline }) => ({ line, noNewline })),
    [
      { line: 'old', noNewline: true },
      { line: 'new', noNewline: false },
    ],
  );
});

test('parsePatch marks a submodule and reads its "Subproject commit" lines as a hunk', () => {
  const text = [
    'diff --git a/lib b/lib',
    'index 1111111..2222222 160000',
    '--- a/lib',
    '+++ b/lib',
    '@@ -1 +1 @@',
    `-Subproject commit ${'1'.repeat(40)}`,
    `+Subproject commit ${'2'.repeat(40)}`,
    '',
  ].join('\n');

  const [file] = parsePatch(text);

  assert.deepEqual(
    { submodule: file.submodule, kinds: file.hunks[0].lines.map((line) => line.kind) },
    { submodule: true, kinds: ['-', '+'] },
  );
});

test('parsePatch unquotes a path git quotes for a control character', () => {
  const text = ['diff --git "a/tab\\there.txt" "b/tab\\there.txt"', 'new file mode 100644', 'index 0000000..e69de29', ''].join('\n');

  assert.equal(parsePatch(text)[0].newPath, 'tab\there.txt');
});

test('parsePatch reads a renamed path holding spaces from its rename lines', () => {
  const text = [
    'diff --git a/old name.txt b/new name.txt',
    'similarity index 100%',
    'rename from old name.txt',
    'rename to new name.txt',
    '',
  ].join('\n');

  const [{ oldPath, newPath }] = parsePatch(text);

  assert.deepEqual({ oldPath, newPath }, { oldPath: 'old name.txt', newPath: 'new name.txt' });
});

test('parsePatch drops the tab git appends to a ---/+++ path holding a space', () => {
  const text = [
    'diff --git a/with space.txt b/with space.txt',
    'deleted file mode 100644',
    'index a1b2c3d..0000000',
    '--- a/with space.txt\t',
    '+++ /dev/null',
    '@@ -1 +0,0 @@',
    '-a',
    '',
  ].join('\n');

  const [{ oldPath, newPath }] = parsePatch(text);

  assert.deepEqual({ oldPath, newPath }, { oldPath: 'with space.txt', newPath: null });
});

test('parsePatch reads an empty patch as no files', () => {
  assert.deepEqual(parsePatch(''), []);
});

test('parsePatch rejects a corrupt hunk header', () => {
  assert.throws(
    () => parsePatch(modified('@@ -1,x +1 @@', '-a')),
    /^Error: parsePatch: expected a hunk header "@@ -<start>\[,<count>\] \+<start>\[,<count>\] @@", got "@@ -1,x \+1 @@"/,
  );
});

test('parsePatch rejects a hunk with fewer lines than its header counts', () => {
  assert.throws(
    () => parsePatch(modified('@@ -1,2 +1,2 @@', ' a')),
    /^Error: parsePatch: expected 1 more old and 1 more new lines in hunk "@@ -1,2 \+1,2 @@"/,
  );
});

test('parsePatch rejects a hunk with more lines than its header counts', () => {
  assert.throws(
    () => parsePatch(modified('@@ -1 +1 @@', '-a', '+b', '+c')),
    /^Error: parsePatch: expected 1 old and 1 new lines in hunk "@@ -1 \+1 @@", got more/,
  );
});

test('parsePatch rejects output that does not start with a diff header', () => {
  assert.throws(() => parsePatch('index a1b2c3d..e5f6a7b 100644\n'), /^Error: parsePatch: expected a "diff --git" header, got "index/);
});
