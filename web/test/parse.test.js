import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseAheadBehind, parseBlobs, parseChanges, parseCommit, parseLog, parseRefs, parseRemotes, parseUpstreams } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const scripted = loadFixtures();
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const bySubject = (subject) => commits.find((commit) => commit.subject === subject);

test('parseLog reads every commit of the scripted history', () => {
  assert.equal(commits.length, 22);
});

test('parseLog reads a root commit with no parents', () => {
  assert.deepEqual(bySubject('Initial commit').parents, []);
});

test('parseLog reads a merge with 2 parents and an octopus merge with 4', () => {
  assert.deepEqual([bySubject('Merge feature/a').parents.length, bySubject('Octopus merge').parents.length], [2, 4]);
});

test('parseLog reads the author, email and time of a commit', () => {
  const { author, email, time } = bySubject('Edit main');

  assert.deepEqual({ author, email, time }, { author: 'Test Author', email: 'author@example.com', time: 1700000120 });
});

test('parseLog decodes a non-ASCII subject and an empty one exactly', () => {
  const subjects = commits.map((commit) => commit.subject);

  assert.deepEqual([subjects.includes('Café ☕'), subjects.filter((subject) => subject === '').length], [true, 1]);
});

test('parseLog keeps the first limit commits of a longer log and flags it as truncated', () => {
  const { log } = recorded(scripted, 'log', { scope: 'all' });

  const parsed = parseLog({ log, limit: 3 });

  assert.deepEqual(
    { subjects: parsed.commits.map((commit) => commit.subject), truncated: parsed.truncated },
    { subjects: ['Empty commit', 'Large file', ''], truncated: true },
  );
});

test('parseLog does not flag a log of exactly limit commits', () => {
  const { log } = recorded(scripted, 'log', { scope: 'all' });

  assert.equal(parseLog({ log, limit: 22 }).truncated, false);
});

test('parseLog reads an empty log as no commits', () => {
  assert.deepEqual(parseLog({ log: '', limit: 50000 }), { commits: [], truncated: false });
});

test('parseLog rejects a field count that is not a multiple of 6', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Subject', 'extra', ''].join('\0');

  assert.throws(() => parseLog({ log, limit: 10 }), /^Error: parseLog: expected groups of 6 NUL-separated fields/);
});

test('parseLog rejects output that does not end in a NUL', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Subject'].join('\0');

  assert.throws(() => parseLog({ log, limit: 10 }), /^Error: parseLog: expected output ending in a NUL/);
});

test('parseLog rejects a time that is not a number of seconds', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', 'yesterday', 'Subject', ''].join('\0');

  assert.throws(() => parseLog({ log, limit: 10 }), /^Error: parseLog: expected a Unix time in seconds, got "yesterday"/);
});

const { refs, head } = parseRefs(recorded(scripted, 'refs'));
const refNamed = (name) => refs.find((ref) => ref.name === name);

test('parseRefs marks the checked-out branch as current and points HEAD at it', () => {
  assert.deepEqual(
    { current: refs.filter((ref) => ref.current).map((ref) => ref.short), head },
    { current: ['main'], head: { hash: bySubject('Empty commit').hash, ref: 'refs/heads/main' } },
  );
});

test('parseRefs skips the symbolic origin/HEAD', () => {
  assert.equal(refNamed('refs/remotes/origin/HEAD'), undefined);
});

test('parseRefs reads origin/main as a remote branch', () => {
  assert.deepEqual(refNamed('refs/remotes/origin/main'), {
    name: 'refs/remotes/origin/main',
    short: 'origin/main',
    kind: 'remote',
    hash: bySubject('Delete docs').hash,
    current: false,
  });
});

test('parseRefs resolves an annotated tag to its commit, not the tag object', () => {
  const { short, kind, hash } = refNamed('refs/tags/v1.0');

  assert.deepEqual({ short, kind, hash }, { short: 'v1.0', kind: 'tag', hash: bySubject('Delete docs').hash });
});

test('parseRefs drops refs/heads/ from a branch name that holds a slash', () => {
  const { short, kind } = refNamed('refs/heads/feature/a');

  assert.deepEqual({ short, kind }, { short: 'feature/a', kind: 'branch' });
});

test('parseRefs reads a detached HEAD with a commit and no branch', () => {
  const forEachRef = 'a1b2c3d4\0\0refs/heads/main\0\0 \n';

  assert.deepEqual(parseRefs({ forEachRef, head: 'e5f6a7b8\n' }).head, { hash: 'e5f6a7b8', ref: null });
});

test('parseRefs reads an unborn HEAD in a repo without refs', () => {
  assert.deepEqual(parseRefs({ forEachRef: '', head: '' }), { refs: [], head: { hash: null, ref: null } });
});

test('parseRefs rejects a ref line without 5 fields', () => {
  assert.throws(
    () => parseRefs({ forEachRef: 'a1b2c3d4\0refs/heads/main\0 \n', head: '' }),
    /^Error: parseRefs: expected 5 NUL-separated fields per ref, got 3/,
  );
});

test('parseUpstreams maps main to origin/main and the other branches to null', () => {
  const upstreams = parseUpstreams(recorded(scripted, 'refs'));

  assert.deepEqual(Object.fromEntries(upstreams), {
    'refs/heads/b': null,
    'refs/heads/c': null,
    'refs/heads/d': null,
    'refs/heads/feature/a': null,
    'refs/heads/main': 'refs/remotes/origin/main',
    'refs/heads/x': null,
    'refs/heads/y': null,
  });
});

test('parseUpstreams reads a repo without branches as an empty map', () => {
  assert.equal(parseUpstreams({ upstreams: '' }).size, 0);
});

test('parseUpstreams rejects a branch line without 2 fields', () => {
  assert.throws(
    () => parseUpstreams({ upstreams: 'refs/heads/main\n' }),
    /^Error: parseUpstreams: expected 2 NUL-separated fields per branch, got 1/,
  );
});

test('parseUpstreams rejects a ref outside refs/heads/', () => {
  assert.throws(
    () => parseUpstreams({ upstreams: 'refs/tags/v1\0\n' }),
    /^Error: parseUpstreams: expected a branch under refs\/heads\/, got "refs\/tags\/v1"/,
  );
});

test('parseUpstreams rejects output that does not end in a newline', () => {
  assert.throws(() => parseUpstreams({ upstreams: 'refs/heads/main\0' }), /^Error: parseUpstreams: expected output ending in a newline/);
});

test('parseRemotes reads the scripted repo\'s origin', () => {
  assert.deepEqual(parseRemotes(recorded(scripted, 'refs')), ['origin']);
});

test('parseRemotes reads a repo without remotes as none', () => {
  assert.deepEqual(parseRemotes({ remotes: '' }), []);
});

test('parseRemotes rejects an empty remote name', () => {
  assert.throws(() => parseRemotes({ remotes: 'origin\n\n' }), /^Error: parseRemotes: expected a remote name on each line, got ""/);
});

test('parseAheadBehind reads main as 4 ahead of and 0 behind origin/main', () => {
  const counts = recorded(scripted, 'aheadBehind', { upstream: 'refs/remotes/origin/main' });

  assert.deepEqual(parseAheadBehind(counts), { ahead: 4, behind: 0 });
});

test('parseAheadBehind rejects anything but 2 tab-separated counts on one line', () => {
  for (const counts of ['4 0\n', '4\t0', '4\t0\n1\t1\n', '4\t-1\n']) {
    assert.throws(
      () => parseAheadBehind({ counts }),
      /^Error: parseAheadBehind: expected 2 tab-separated counts on one line, got /,
      JSON.stringify(counts),
    );
  }
});

const details = (subject) => parseCommit(recorded(scripted, 'commit', { hash: bySubject(subject).hash }));

test('parseCommit reads a merge commit\'s parents, author, committer and message', () => {
  const merge = bySubject('Merge feature/a');

  assert.deepEqual(details('Merge feature/a'), {
    hash: merge.hash,
    parents: merge.parents,
    author: 'Test Author',
    authorEmail: 'author@example.com',
    authorTime: 1700000360,
    committer: 'Test Committer',
    committerEmail: 'committer@example.com',
    committerTime: 1700000360,
    message: 'Merge feature/a',
  });
});

test('parseCommit reads a root commit with no parents', () => {
  assert.deepEqual(details('Initial commit').parents, []);
});

test('parseCommit decodes a non-ASCII message and an empty one exactly', () => {
  assert.deepEqual([details('Café ☕').message, details('').message], ['Café ☕', '']);
});

test('parseCommit keeps a message body and drops only the trailing newlines', () => {
  const show = ['a1b2', '', 'A', 'a@example.com', '1', 'C', 'c@example.com', '2', 'Subject\n\nBody line\n\n'].join('\0');

  assert.equal(parseCommit({ show }).message, 'Subject\n\nBody line');
});

test('parseCommit rejects output without 9 fields', () => {
  assert.throws(() => parseCommit({ show: 'a1b2\0\0A\0a@example.com\n' }), /^Error: parseCommit: expected 9 NUL-separated fields, got 4/);
});

const changes = (subject, parent = bySubject(subject).parents[0] ?? 'empty') =>
  parseChanges(recorded(scripted, 'changes', { hash: bySubject(subject).hash, parent }));
const zeros = '0'.repeat(40);

test('parseChanges reads a rename with its old path and similarity', () => {
  const [{ status, path, oldPath, similarity, added, deleted }] = changes('Rename util');

  assert.deepEqual(
    { status, path, oldPath, similarity, added, deleted },
    { status: 'R', path: 'src/helpers.txt', oldPath: 'src/util.txt', similarity: 83, added: 1, deleted: 1 },
  );
});

test('parseChanges reads a copy next to the change to its source', () => {
  const summary = changes('Copy main').map(({ status, path, oldPath, similarity, added }) => ({
    status,
    path,
    oldPath,
    similarity,
    added,
  }));

  assert.deepEqual(summary, [
    { status: 'C', path: 'src/app/copy.txt', oldPath: 'src/app/main.txt', similarity: 100, added: 0 },
    { status: 'M', path: 'src/app/main.txt', oldPath: null, similarity: null, added: 1 },
  ]);
});

test('parseChanges reads a deletion with an empty new side', () => {
  const [{ status, path, newMode, newBlob, added, deleted }] = changes('Delete docs');

  assert.deepEqual(
    { status, path, newMode, newBlob, added, deleted },
    { status: 'D', path: 'docs/a.md', newMode: '000000', newBlob: zeros, added: 0, deleted: 3 },
  );
});

test('parseChanges reads a mode change with no changed lines', () => {
  const [{ status, path, oldMode, newMode, added, deleted }] = changes('Make script executable');

  assert.deepEqual(
    { status, path, oldMode, newMode, added, deleted },
    { status: 'M', path: 'README.md', oldMode: '100644', newMode: '100755', added: 0, deleted: 0 },
  );
});

test('parseChanges gives a binary file null line counts', () => {
  const { added, deleted } = changes('Binary and LFS').find((change) => change.path === 'assets/logo.png');

  assert.deepEqual({ added, deleted }, { added: null, deleted: null });
});

test('parseChanges decodes a non-ASCII path exactly', () => {
  assert.deepEqual(
    changes('Café ☕').map(({ status, path }) => ({ status, path })),
    [{ status: 'A', path: 'données/naïve.txt' }],
  );
});

test('parseChanges reads a root commit against the empty tree as added files', () => {
  const files = changes('Initial commit').map(({ status, path }) => `${status} ${path}`);

  assert.deepEqual(files, ['A .gitattributes', 'A README.md', 'A assets/logo.png', 'A src/app/main.txt', 'A src/util.txt']);
});

test('parseChanges gives a merge a different change list against each parent', () => {
  const [first, second] = bySubject('Merge feature/a').parents;
  const paths = (parent) => changes('Merge feature/a', parent).map((change) => change.path);

  assert.deepEqual(
    { first: paths(first), second: paths(second) },
    { first: ['docs/a.md', 'src/app/copy.txt', 'src/app/main.txt'], second: [] },
  );
});

test('parseChanges rejects an unknown status letter', () => {
  const diffTree = `:100644 100644 a1b2c3d4 e5f6a7b8 X\0file.txt\0` + `1\t1\tfile.txt\0`;

  assert.throws(() => parseChanges({ diffTree }), /^Error: parseChanges: expected a status of A, M, D, R, C or T, got "X"/);
});

test('parseChanges rejects a raw entry without a numstat entry', () => {
  const diffTree = `:100644 100644 a1b2c3d4 e5f6a7b8 M\0file.txt\0`;

  assert.throws(() => parseChanges({ diffTree }), /^Error: parseChanges: expected a numstat entry for "file.txt"/);
});

test('parseChanges rejects a numstat entry without a raw entry', () => {
  const diffTree = `:100644 100644 a1b2c3d4 e5f6a7b8 M\0file.txt\0` + `1\t1\tfile.txt\0` + `2\t0\tother.txt\0`;

  assert.throws(() => parseChanges({ diffTree }), /^Error: parseChanges: expected a raw entry for "other.txt"/);
});

const blobsOf = (subject, path) => {
  const { oldBlob, newBlob } = changes(subject).find((change) => change.path === path);
  return { oldBlob, newBlob, blobs: parseBlobs(recorded(scripted, 'blobs', { ids: [oldBlob, newBlob] })) };
};

test('parseBlobs reads both sides of an LFS pointer change as LFS objects with their sizes', () => {
  const { oldBlob, newBlob, blobs } = blobsOf('Update LFS', 'models/hull.lfs.bin');

  assert.deepEqual(
    [blobs.get(oldBlob), blobs.get(newBlob)],
    [
      { id: oldBlob, type: 'blob', size: 130, lfs: { oid: '1a2b'.repeat(16), size: 12345 } },
      { id: newBlob, type: 'blob', size: 130, lfs: { oid: '3c4d'.repeat(16), size: 23456 } },
    ],
  );
});

test('parseBlobs reads a binary file that is not an LFS pointer with its size and no lfs', () => {
  const { oldBlob, newBlob, blobs } = blobsOf('Binary and LFS', 'assets/logo.png');

  assert.deepEqual(
    [blobs.get(oldBlob), blobs.get(newBlob)],
    [
      { id: oldBlob, type: 'blob', size: 16, lfs: null },
      { id: newBlob, type: 'blob', size: 20, lfs: null },
    ],
  );
});

test('parseBlobs reads a blob too large for its content to be returned', () => {
  const id = changes('Large file')[0].newBlob;

  assert.deepEqual(parseBlobs(recorded(scripted, 'blobs', { ids: [id] })).get(id), { id, type: 'blob', size: 38893, lfs: null });
});

test('parseBlobs reads an empty blob', () => {
  const id = changes('Café ☕')[0].newBlob;

  assert.deepEqual(parseBlobs(recorded(scripted, 'blobs', { ids: [id] })).get(id), { id, type: 'blob', size: 0, lfs: null });
});

test('parseBlobs leaves out an object git reports missing', () => {
  const check = `${zeros} missing\na1b2c3d4 blob 2\n`;

  const blobs = parseBlobs({ check, small: 'a1b2c3d4 blob 2\nx\n\n' });

  assert.deepEqual([...blobs.keys()], ['a1b2c3d4']);
});

test('parseBlobs does not read a pointer-like file without an oid as LFS', () => {
  const text = 'version https://git-lfs.github.com/spec/v1\nsize 42\n';

  const blobs = parseBlobs({ check: `a1b2c3d4 blob ${text.length}\n`, small: `a1b2c3d4 blob ${text.length}\n${text}\n` });

  assert.equal(blobs.get('a1b2c3d4').lfs, null);
});

test('parseBlobs rejects a check line that is neither an object nor missing', () => {
  assert.throws(
    () => parseBlobs({ check: 'a1b2c3d4 blob\n', small: '' }),
    /^Error: parseBlobs: expected "<id> <type> <size>" or "<id> missing"/,
  );
});

test('parseBlobs rejects contents that do not follow the checked objects', () => {
  assert.throws(
    () => parseBlobs({ check: 'a1b2c3d4 blob 2\n', small: 'e5f6a7b8 blob 2\nx\n\n' }),
    /^Error: parseBlobs: expected the contents of a1b2c3d4/,
  );
});
