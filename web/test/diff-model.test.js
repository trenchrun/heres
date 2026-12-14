import { test } from 'node:test';
import assert from 'node:assert/strict';
import { addsWholeFile, blobIds, classify, splitRows, uncommittedBlobIds, unifiedRows } from '../js/diff-model.js';
import { findPatch, parsePatch } from '../js/diff-parse.js';
import { parseBlobs, parseWorking } from '../js/parse.js';
import { loadFixtures, recordedDiff, recordedUncommitted } from './helpers.js';

const scripted = loadFixtures();

function recordedFile(subject, path) {
  const { change, diff, blobs } = recordedDiff(scripted, subject, path);
  return { change, file: findPatch(parsePatch(diff), path), blobs: parseBlobs(blobs), size: diff.length };
}

function classified(subject, path) {
  const { change, file, blobs, size } = recordedFile(subject, path);
  return classify(change, file, blobs, size);
}

const zeros = '0'.repeat(40);
const change = (fields = {}) => ({
  status: 'M',
  path: 'f',
  oldPath: null,
  similarity: null,
  oldMode: '100644',
  newMode: '100644',
  oldBlob: 'a1b2c3d4',
  newBlob: 'e5f6a7b8',
  added: 1,
  deleted: 1,
  ...fields,
});
const filePatch = (fields = {}) => ({
  oldPath: 'f',
  newPath: 'f',
  oldMode: '100644',
  newMode: '100644',
  binary: false,
  submodule: false,
  hunks: [],
  ...fields,
});
const hunkOf = (count) => ({
  header: `@@ -0,0 +1,${count} @@`,
  oldStart: 0,
  oldCount: 0,
  newStart: 1,
  newCount: count,
  lines: Array.from({ length: count }, (_, index) => ({ kind: '+', text: 'x', oldLine: null, newLine: index + 1, noNewline: false })),
});
const lfsBlob = (id, size, oid) => [id, { id, type: 'blob', size: 130, lfs: { oid: oid.repeat(64 / oid.length), size } }];

test('classify reads an LFS pointer change as lfs with both object sizes and short oids', () => {
  assert.deepEqual(classified('Update LFS', 'models/hull.lfs.bin'), {
    state: 'lfs',
    old: { size: 12345, oid: '1a2b1a2b' },
    new: { size: 23456, oid: '3c4d3c4d' },
  });
});

test('classify reads a binary file as binary with both blob sizes', () => {
  assert.deepEqual(classified('Binary and LFS', 'assets/logo.png'), { state: 'binary', oldSize: 16, newSize: 20 });
});

test('classify reads an added binary file with no old size', () => {
  assert.deepEqual(classified('Initial commit', 'assets/logo.png'), { state: 'binary', oldSize: null, newSize: 16 });
});

test('classify reads a mode change without content changes as modeOnly', () => {
  assert.deepEqual(classified('Make script executable', 'README.md'), { state: 'modeOnly', oldMode: '100644', newMode: '100755' });
});

test('classify reads a copy at 100% similarity as unchangedRename', () => {
  assert.deepEqual(classified('Copy main', 'src/app/copy.txt'), { state: 'unchangedRename' });
});

test('classify reads an empty added file as empty', () => {
  assert.deepEqual(classified('Café ☕', 'données/naïve.txt'), { state: 'empty' });
});

test('classify reads a 4,000-line diff as large with its line count and size', () => {
  const { change: bigChange, file, blobs, size } = recordedFile('Large file', 'big.txt');

  assert.deepEqual(classify(bigChange, file, blobs, size), { state: 'large', lines: 4000, size });
});

test('classify reads a modified text file as text', () => {
  assert.deepEqual(classified('Edit main', 'src/app/main.txt'), { state: 'text' });
});

test('classify reads a submodule change as submodule with its old and new commits', () => {
  const old = '1'.repeat(40);
  const updated = '2'.repeat(40);
  const file = filePatch({ oldMode: '160000', newMode: '160000', submodule: true, hunks: [hunkOf(1)] });

  assert.deepEqual(classify(change({ oldMode: '160000', newMode: '160000', oldBlob: old, newBlob: updated }), file, new Map(), 100), {
    state: 'submodule',
    oldCommit: old,
    newCommit: updated,
  });
});

test('classify reads an added submodule with no old commit', () => {
  const added = '2'.repeat(40);
  const file = filePatch({ oldPath: null, oldMode: null, newMode: '160000', submodule: true, hunks: [hunkOf(1)] });

  const result = classify(change({ status: 'A', oldMode: '000000', newMode: '160000', oldBlob: zeros, newBlob: added }), file, new Map(), 100);

  assert.deepEqual(result, { state: 'submodule', oldCommit: null, newCommit: added });
});

test('classify reads a file converted to LFS as lfs with the old blob\'s size and no old oid', () => {
  const blobs = new Map([['a1b2c3d4', { id: 'a1b2c3d4', type: 'blob', size: 5000, lfs: null }], lfsBlob('e5f6a7b8', 5000, 'ab')]);

  assert.deepEqual(classify(change({ added: null, deleted: null }), filePatch({ binary: true }), blobs, 100), {
    state: 'lfs',
    old: { size: 5000, oid: null },
    new: { size: 5000, oid: 'abababab' },
  });
});

test('classify puts lfs before binary', () => {
  const blobs = new Map([lfsBlob('a1b2c3d4', 1, 'aa'), lfsBlob('e5f6a7b8', 2, 'bb')]);

  assert.equal(classify(change(), filePatch({ binary: true }), blobs, 100).state, 'lfs');
});

test('classify puts binary before modeOnly', () => {
  const file = filePatch({ binary: true, newMode: '100755' });

  assert.equal(classify(change({ newMode: '100755' }), file, new Map(), 100).state, 'binary');
});

test('classify puts modeOnly before unchangedRename', () => {
  const renamed = change({ status: 'R', oldPath: 'e', similarity: 100, newMode: '100755' });

  assert.equal(classify(renamed, filePatch({ oldPath: 'e', newMode: '100755' }), new Map(), 100).state, 'modeOnly');
});

test('classify reads a diff of exactly 3,000 lines as text', () => {
  assert.equal(classify(change(), filePatch({ hunks: [hunkOf(3000)] }), new Map(), 100).state, 'text');
});

test('classify reads a diff of 3,001 lines as large', () => {
  assert.equal(classify(change(), filePatch({ hunks: [hunkOf(3001)] }), new Map(), 100).state, 'large');
});

test('classify reads a raw diff of exactly 1 MB as text', () => {
  assert.equal(classify(change(), filePatch({ hunks: [hunkOf(1)] }), new Map(), 1024 * 1024).state, 'text');
});

test('classify reads a raw diff over 1 MB as large', () => {
  assert.equal(classify(change(), filePatch({ hunks: [hunkOf(1)] }), new Map(), 1024 * 1024 + 1).state, 'large');
});

function classifiedUncommitted(path) {
  const { change, diff, working, blobs } = recordedUncommitted(scripted, path);
  return classify(change, findPatch(parsePatch(diff), path), parseBlobs(blobs), diff.length, parseWorking({ working }));
}

test('classify reads an uncommitted LFS pointer change as lfs, from HEAD\'s pointer to the working pointer', () => {
  assert.deepEqual(classifiedUncommitted('models/hull.lfs.bin'), {
    state: 'lfs',
    old: { size: 23456, oid: '3c4d3c4d' },
    new: { size: 34567, oid: '5e6f5e6f' },
  });
});

test('classify reads an LFS file smudged in the working tree as lfs, from HEAD\'s pointer to the file\'s size on disk', () => {
  const blobs = new Map([lfsBlob('a1b2c3d4', 5000, 'ab')]);
  const file = filePatch({ binary: true });

  assert.deepEqual(classify(change({ newBlob: zeros }), file, blobs, 100, { size: 5012, lfs: null }), {
    state: 'lfs',
    old: { size: 5000, oid: 'abababab' },
    new: { size: 5012, oid: null },
  });
});

test('classify reads an uncommitted binary change with HEAD\'s size and the working file\'s size', () => {
  assert.deepEqual(classifiedUncommitted('assets/logo.png'), { state: 'binary', oldSize: 20, newSize: 24 });
});

test('classify reads an untracked binary file with no old size and the working file\'s size', () => {
  assert.deepEqual(classifiedUncommitted('notes/data.bin'), { state: 'binary', oldSize: null, newSize: 4 });
});

test('classify gives a deleted LFS file no new side', () => {
  const blobs = new Map([lfsBlob('a1b2c3d4', 5000, 'ab')]);
  const deleted = change({ status: 'D', newMode: '000000', newBlob: zeros });

  assert.deepEqual(classify(deleted, filePatch({ newPath: null, newMode: null, binary: true }), blobs, 100, null), {
    state: 'lfs',
    old: { size: 5000, oid: 'abababab' },
    new: null,
  });
});

test('classify reads an uncommitted deletion as text, and an untracked empty file as empty', () => {
  assert.deepEqual([classifiedUncommitted('c.txt'), classifiedUncommitted('notes/empty.txt')], [{ state: 'text' }, { state: 'empty' }]);
});

test('classify reads an untracked file over 3,000 lines as large', () => {
  assert.equal(classifiedUncommitted('logs/run.log').state, 'large');
});

test('classify takes the working side over the new blob of a staged change', () => {
  const blobs = new Map([
    ['a1b2c3d4', { id: 'a1b2c3d4', type: 'blob', size: 10, lfs: null }],
    ['e5f6a7b8', { id: 'e5f6a7b8', type: 'blob', size: 20, lfs: null }],
  ]);

  assert.deepEqual(classify(change(), filePatch({ binary: true }), blobs, 100, { size: 30, lfs: null }), {
    state: 'binary',
    oldSize: 10,
    newSize: 30,
  });
});

test('uncommittedBlobIds lists only the old blob of a tracked change', () => {
  assert.deepEqual(uncommittedBlobIds(change({ newBlob: zeros })), ['a1b2c3d4']);
});

test('uncommittedBlobIds lists nothing for an untracked file or a staged added file', () => {
  const untracked = { ...change({ status: 'A', oldMode: '000000', newMode: null, oldBlob: null, newBlob: null }), untracked: true };
  const added = change({ status: 'A', oldMode: '000000', oldBlob: zeros, newBlob: zeros });

  assert.deepEqual([uncommittedBlobIds(untracked), uncommittedBlobIds(added)], [[], []]);
});

test('uncommittedBlobIds lists the base blob of an untracked file the base holds', () => {
  const kept = { ...change({ newMode: null, newBlob: null }), untracked: true };

  assert.deepEqual(uncommittedBlobIds(kept), ['a1b2c3d4']);
});

test('addsWholeFile is true only for an untracked file the base lacks', () => {
  const untracked = (status) => ({ ...change({ status, newMode: null, newBlob: null }), untracked: true });

  assert.deepEqual(
    [addsWholeFile(untracked('A')), addsWholeFile(untracked('M')), addsWholeFile({ ...change(), untracked: false })],
    [true, false, false],
  );
});

test('uncommittedBlobIds lists nothing for a submodule', () => {
  assert.deepEqual(uncommittedBlobIds(change({ oldMode: '160000', newMode: '160000', newBlob: zeros })), []);
});

const lineText = (side) => side && side.line.kind + side.line.text;
const modified = (...hunkLines) =>
  parsePatch(['diff --git a/f b/f', 'index a1b2c3d..e5f6a7b 100644', '--- a/f', '+++ b/f', ...hunkLines, ''].join('\n'))[0];

test('blobIds lists both blobs of a modified file', () => {
  assert.deepEqual(blobIds(change()), ['a1b2c3d4', 'e5f6a7b8']);
});

test('blobIds lists only the side that exists for an added and a deleted file', () => {
  const added = change({ status: 'A', oldMode: '000000', oldBlob: zeros });
  const deleted = change({ status: 'D', newMode: '000000', newBlob: zeros });

  assert.deepEqual([blobIds(added), blobIds(deleted)], [['e5f6a7b8'], ['a1b2c3d4']]);
});

test('blobIds lists nothing for a submodule change', () => {
  assert.deepEqual(blobIds(change({ oldMode: '160000', newMode: '160000' })), []);
});

test('blobIds lists only the old blob of a file replaced by a submodule', () => {
  assert.deepEqual(blobIds(change({ status: 'T', newMode: '160000' })), ['a1b2c3d4']);
});

test('splitRows puts context on both sides and fills the shorter side of a change block with null', () => {
  const file = modified('@@ -1,4 +1,3 @@', ' a', '-b', '-c', '+B', ' d');

  const rows = splitRows(file).map((row) => (row.type === 'hunk' ? row.header : [lineText(row.left), lineText(row.right)]));

  assert.deepEqual(rows, ['@@ -1,4 +1,3 @@', [' a', ' a'], ['-b', '+B'], ['-c', null], [' d', ' d']]);
});

test('splitRows fills the left side of an added-only block with null', () => {
  const file = modified('@@ -1 +1,2 @@', ' a', '+b');

  const rows = splitRows(file).slice(1).map((row) => [lineText(row.left), lineText(row.right)]);

  assert.deepEqual(rows, [
    [' a', ' a'],
    [null, '+b'],
  ]);
});

test('splitRows gives a paired row\'s sides their word ranges', () => {
  const { file } = recordedFile('Edit main', 'src/app/main.txt');

  const row = splitRows(file).find((candidate) => candidate.type === 'pair' && candidate.left?.line.kind === '-');

  assert.deepEqual([row.left.ranges, row.right.ranges], [[[16, 17]], [[16, 17]]]);
});

test('unifiedRows lists each hunk header followed by its lines with their word ranges', () => {
  const { file } = recordedFile('Edit main', 'src/app/main.txt');

  const rows = unifiedRows(file).map((row) => (row.type === 'hunk' ? row.header : [row.line.kind + row.line.text, row.ranges]));

  assert.deepEqual(rows.slice(0, 5), [
    '@@ -1,6 +1,6 @@',
    [' line 1', []],
    [' line 2', []],
    ['-let total = a + b', [[16, 17]]],
    ['+let total = a + c', [[16, 17]]],
  ]);
});
