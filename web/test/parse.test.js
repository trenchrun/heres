import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  parseAheadBehind,
  parseBlobs,
  parseChanges,
  parseCommit,
  parseLog,
  parseOriginHead,
  parseRefs,
  parseRemotes,
  parseTracks,
  parseUncommitted,
  parseUpstreams,
  parseUserEmail,
  parseWorking,
  parseWorktrees,
  statusCount,
} from '../js/parse.js';
import { loadFixtures, recorded, recordedUncommitted } from './helpers.js';

const scripted = loadFixtures();
const website = loadFixtures('website');
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const bySubject = (subject) => commits.find((commit) => commit.subject === subject);

test('parseLog reads every commit of the scripted history', () => {
  assert.equal(commits.length, 24);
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
    { subjects: ['Update the hull', 'Work on z', 'Empty commit'], truncated: true },
  );
});

test('parseLog does not flag a log of exactly limit commits', () => {
  const { log } = recorded(scripted, 'log', { scope: 'all' });

  assert.equal(parseLog({ log, limit: 24 }).truncated, false);
});

test('parseLog reads an empty log as no commits', () => {
  assert.deepEqual(parseLog({ log: '', limit: 50000 }), { commits: [], truncated: false });
});

test('parseLog reads no co-authors, one, and several in trailer order', () => {
  const log = [
    ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Alone', ''],
    ['c3d4', 'a1b2', 'Name', 'name@example.com', '1700000060', 'Pair', 'Claude Sonnet 5 <noreply@anthropic.com>'],
    ['e5f6', 'c3d4', 'Name', 'name@example.com', '1700000120', 'Mob', 'Ada <ada@example.com>\x1fCopilot <1+copilot@users.noreply.github.com>'],
  ].flat().join('\0') + '\0';

  const { commits: parsed } = parseLog({ log, limit: 10 });

  assert.deepEqual(parsed.map((commit) => commit.coauthors), [
    [],
    [{ name: 'Claude Sonnet 5', email: 'noreply@anthropic.com' }],
    [{ name: 'Ada', email: 'ada@example.com' }, { name: 'Copilot', email: '1+copilot@users.noreply.github.com' }],
  ]);
});

test('parseLog reads a co-author without an email as a name, and an email as the text in the last <>', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Odd', 'aider (gpt-5)\x1fBot <v2> <bot@example.com>\x1f<anon@example.com>', ''];

  const { commits: [commit] } = parseLog({ log: log.join('\0'), limit: 10 });

  assert.deepEqual(commit.coauthors, [
    { name: 'aider (gpt-5)', email: '' },
    { name: 'Bot <v2>', email: 'bot@example.com' },
    { name: '', email: 'anon@example.com' },
  ]);
});

test('parseLog reads the scripted commits\' Co-authored-by trailers in any case, in trailer order, and no co-authors on the others', () => {
  const withCoauthors = Object.fromEntries(commits.filter((commit) => commit.coauthors.length > 0).map((commit) => [commit.subject, commit.coauthors]));

  assert.deepEqual(withCoauthors, {
    'Work on x': [{ name: 'Codex', email: 'noreply@openai.com' }, { name: 'Jane Doe', email: 'jane@example.com' }],
    'Add d': [{ name: 'Corp Bot', email: 'bot@corp.example' }],
    'Copy main': [{ name: 'Jane Doe', email: 'jane@example.com' }],
    'Add feature A': [{ name: 'Claude Sonnet 5', email: 'noreply@anthropic.com' }],
  });
});

test('parseLog rejects a field count that is not a multiple of 7', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Subject', '', 'extra', ''].join('\0');

  assert.throws(() => parseLog({ log, limit: 10 }), /^Error: parseLog: expected groups of 7 NUL-separated fields/);
});

test('parseLog rejects output that does not end in a NUL', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', '1700000000', 'Subject', 'Ada <ada@example.com>'].join('\0');

  assert.throws(() => parseLog({ log, limit: 10 }), /^Error: parseLog: expected output ending in a NUL/);
});

test('parseLog rejects a time that is not a number of seconds', () => {
  const log = ['a1b2', '', 'Name', 'name@example.com', 'yesterday', 'Subject', '', ''].join('\0');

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

test('parseOriginHead reads the ref origin/HEAD points at', () => {
  assert.equal(parseOriginHead(recorded(website, 'refs')), 'refs/remotes/origin/main');
});

test('parseOriginHead reads null without origin/HEAD', () => {
  assert.equal(parseOriginHead({ forEachRef: 'a1b2c3d4\0\0refs/heads/main\0\0*\n' }), null);
});

test('parseOriginHead reads null for a repo without refs', () => {
  assert.equal(parseOriginHead({ forEachRef: '' }), null);
});

test('parseOriginHead rejects a ref line without 5 fields', () => {
  assert.throws(
    () => parseOriginHead({ forEachRef: 'a1b2c3d4\0refs/remotes/origin/HEAD\0refs/remotes/origin/main\n' }),
    /^Error: parseOriginHead: expected 5 NUL-separated fields per ref, got 3/,
  );
});

test('parseOriginHead rejects output that does not end in a newline', () => {
  assert.throws(() => parseOriginHead({ forEachRef: 'a1b2c3d4\0\0refs/heads/main\0\0*' }), /^Error: parseOriginHead: expected output ending in a newline/);
});

test('parseUpstreams maps main and b to their upstreams, squashed, abandoned and z to their gone upstreams and the other branches to null', () => {
  const upstreams = parseUpstreams(recorded(scripted, 'refs'));

  assert.deepEqual(Object.fromEntries(upstreams), {
    'refs/heads/abandoned': 'refs/remotes/origin/abandoned',
    'refs/heads/b': 'refs/remotes/origin/b',
    'refs/heads/c': null,
    'refs/heads/d': null,
    'refs/heads/feature/a': null,
    'refs/heads/main': 'refs/remotes/origin/main',
    'refs/heads/squashed': 'refs/remotes/origin/squashed',
    'refs/heads/x': null,
    'refs/heads/y': null,
    'refs/heads/z': 'refs/remotes/origin/z',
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

test('parseUserEmail reads the website repo\'s user.email', () => {
  assert.equal(parseUserEmail(recorded(website, 'refs')), 'you@example.com');
});

test('parseUserEmail reads the scripted repo\'s unset user.email as null', () => {
  assert.equal(parseUserEmail(recorded(scripted, 'refs')), null);
});

test('parseUserEmail rejects output that does not end in a NUL', () => {
  assert.throws(
    () => parseUserEmail({ userEmail: 'you@example.com\n' }),
    /^Error: parseUserEmail: expected the value followed by a NUL, got "you@example.com\\n"/,
  );
});

const worktree = (fields) => ({ head: null, branch: null, detached: false, bare: false, locked: null, prunable: false, ...fields });
const withHeads = scripted.requests.find((entry) => entry.kind === 'log' && entry.params.heads !== undefined).reply.data;
const detachedWork = parseLog(withHeads).commits.find((commit) => commit.subject === 'Detached work');

test('parseWorktrees reads the scripted main worktree, the branch worktrees, the detached one and the stale one', () => {
  assert.deepEqual(parseWorktrees(recorded(scripted, 'refs')), [
    worktree({ path: '/fixtures/scripted', head: bySubject('Empty commit').hash, branch: 'refs/heads/main' }),
    worktree({ path: '/fixtures/agent-detached', head: detachedWork.hash, detached: true }),
    worktree({ path: '/fixtures/squashed', head: bySubject('Update the hull').hash, branch: 'refs/heads/squashed' }),
    worktree({ path: '/fixtures/stale', head: bySubject('Empty commit').hash, detached: true, prunable: true }),
    worktree({ path: '/fixtures/x', head: bySubject('Merge y into x').hash, branch: 'refs/heads/x', locked: 'agent running' }),
    worktree({ path: '/fixtures/y', head: bySubject('Merge x into y').hash, branch: 'refs/heads/y' }),
    worktree({ path: '/fixtures/z', head: bySubject('Work on z').hash, branch: 'refs/heads/z' }),
  ]);
});

test('parseWorktrees reads locked without a reason as an empty reason', () => {
  const [parsed] = parseWorktrees({ worktrees: `worktree /w\0HEAD ${'a'.repeat(40)}\0detached\0locked\0\0` });

  assert.equal(parsed.locked, '');
});

test('parseWorktrees reads a bare entry without a HEAD', () => {
  assert.deepEqual(parseWorktrees({ worktrees: 'worktree /repo.git\0bare\0\0' }), [worktree({ path: '/repo.git', bare: true })]);
});

test('parseWorktrees reads an unborn HEAD of 40 or 64 zeros as no HEAD', () => {
  const worktrees = ['0'.repeat(40), '0'.repeat(64)].map((zeros) => `worktree /w\0HEAD ${zeros}\0branch refs/heads/new\0\0`).join('');

  assert.deepEqual(parseWorktrees({ worktrees }).map((parsed) => parsed.head), [null, null]);
});

test('parseWorktrees reads a 64-digit hash', () => {
  const [parsed] = parseWorktrees({ worktrees: `worktree /w\0HEAD ${'b'.repeat(64)}\0detached\0\0` });

  assert.equal(parsed.head, 'b'.repeat(64));
});

test('parseWorktrees ignores an attribute it does not know', () => {
  const [parsed] = parseWorktrees({ worktrees: `worktree /w\0HEAD ${'a'.repeat(40)}\0branch refs/heads/w\0sparse cone\0\0` });

  assert.deepEqual(parsed, worktree({ path: '/w', head: 'a'.repeat(40), branch: 'refs/heads/w' }));
});

test('parseWorktrees rejects output that does not end in a NUL', () => {
  assert.throws(() => parseWorktrees({ worktrees: 'worktree /w\0bare' }), /^Error: parseWorktrees: expected output ending in a NUL/);
});

test('parseWorktrees rejects a record that does not start with its worktree path', () => {
  assert.throws(
    () => parseWorktrees({ worktrees: `worktree /w\0bare\0\0HEAD ${'a'.repeat(40)}\0\0` }),
    /^Error: parseWorktrees: expected a record starting with "worktree <path>", got "HEAD a{40}"/,
  );
});

test('parseWorktrees rejects a HEAD that is not a 40- or 64-digit hash', () => {
  for (const head of ['a1b2c3d4', 'g'.repeat(40), 'a'.repeat(41)]) {
    assert.throws(
      () => parseWorktrees({ worktrees: `worktree /w\0HEAD ${head}\0detached\0\0` }),
      /^Error: parseWorktrees: expected HEAD's hash of 40 or 64 hexadecimal digits, got /,
      head,
    );
  }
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

test('parseTracks reads the recorded branches: b behind, main ahead, abandoned, squashed and z gone, the others level', () => {
  const tracks = parseTracks(recorded(scripted, 'tracks'));
  const level = { ahead: 0, behind: 0, gone: false };
  const gone = { ahead: 0, behind: 0, gone: true };

  assert.deepEqual(Object.fromEntries(tracks), {
    'refs/heads/abandoned': gone,
    'refs/heads/b': { ahead: 0, behind: 3, gone: false },
    'refs/heads/c': level,
    'refs/heads/d': level,
    'refs/heads/feature/a': level,
    'refs/heads/main': { ahead: 4, behind: 0, gone: false },
    'refs/heads/squashed': gone,
    'refs/heads/x': level,
    'refs/heads/y': level,
    'refs/heads/z': gone,
  });
});

test('parseTracks reads a branch both ahead and behind', () => {
  const tracks = parseTracks({ tracks: 'refs/heads/topic\0ahead 2, behind 15\n' });

  assert.deepEqual(tracks.get('refs/heads/topic'), { ahead: 2, behind: 15, gone: false });
});

test('parseTracks reads no output as no branches', () => {
  assert.equal(parseTracks({ tracks: '' }).size, 0);
});

test('parseTracks rejects a track it doesn\'t know, naming the expected forms', () => {
  for (const track of ['behind 3, ahead 1', 'ahead', 'ahead -1', 'up to date', '[gone]']) {
    assert.throws(
      () => parseTracks({ tracks: `refs/heads/topic\0${track}\n` }),
      /^Error: parseTracks: expected a track of "ahead N", "behind N", "ahead N, behind M", "gone" or nothing, got /,
      track,
    );
  }
});

test('parseTracks rejects a line without a branch and a track', () => {
  for (const tracks of ['refs/heads/topic\n', 'refs/heads/topic\0gone\0x\n', 'refs/remotes/origin/topic\0\n', 'refs/heads/topic\0gone']) {
    assert.throws(() => parseTracks({ tracks }), /^Error: parseTracks: expected /, JSON.stringify(tracks));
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

const uncommitted = recorded(scripted, 'uncommitted');
const parsedUncommitted = parseUncommitted(uncommitted);
const uncommittedAt = (path) => parsedUncommitted.changes.find((change) => change.path === path);
const summarized = ({ status, path, oldPath, added, deleted, untracked, conflicted, repository }) => ({
  status,
  path,
  oldPath,
  added,
  deleted,
  untracked,
  conflicted,
  repository,
});

test('parseUncommitted reads the recorded HEAD', () => {
  assert.equal(parsedUncommitted.head, bySubject('Empty commit').hash);
});

test('parseUncommitted lists each changed path once, tracked changes first, then the untracked ones', () => {
  assert.deepEqual(parsedUncommitted.changes.map((change) => change.path), [
    'README.md',
    'assets/logo.png',
    'b.txt',
    'c.txt',
    'd.txt',
    'models/hull.lfs.bin',
    'src/app/copied.txt',
    'src/app/main.txt',
    'src/helpers.txt',
    'latest.log',
    'logs/run.log',
    'notes/data.bin',
    'notes/empty.txt',
    'notes/todo.md',
    'vendor/lib',
  ]);
});

test('parseUncommitted reads an unstaged word edit with its counts', () => {
  assert.deepEqual(summarized(uncommittedAt('src/app/main.txt')), {
    status: 'M',
    path: 'src/app/main.txt',
    oldPath: null,
    added: 1,
    deleted: 1,
    untracked: false,
    conflicted: false,
    repository: false,
  });
});

test('parseUncommitted reads a file edited both staged and unstaged as one change against HEAD', () => {
  const { status, added, deleted } = uncommittedAt('src/helpers.txt');

  assert.deepEqual({ status, added, deleted }, { status: 'M', added: 2, deleted: 2 });
});

test('parseUncommitted reads a staged move once, as a rename', () => {
  const { status, oldPath, similarity } = uncommittedAt('src/app/copied.txt');

  assert.deepEqual(
    { status, oldPath, similarity, oldListed: uncommittedAt('src/app/copy.txt') },
    { status: 'R', oldPath: 'src/app/copy.txt', similarity: 100, oldListed: undefined },
  );
});

test('parseUncommitted reads an unstaged and a staged deletion', () => {
  const deletion = (path) => {
    const { status, newMode, added, deleted } = uncommittedAt(path);
    return { status, newMode, added, deleted };
  };

  assert.deepEqual([deletion('c.txt'), deletion('d.txt')], [
    { status: 'D', newMode: '000000', added: 0, deleted: 1 },
    { status: 'D', newMode: '000000', added: 0, deleted: 1 },
  ]);
});

test('parseUncommitted reads a mode change with no changed lines', () => {
  const { status, oldMode, newMode, added, deleted } = uncommittedAt('README.md');

  assert.deepEqual({ status, oldMode, newMode, added, deleted }, { status: 'M', oldMode: '100755', newMode: '100644', added: 0, deleted: 0 });
});

test('parseUncommitted gives a binary change null counts', () => {
  const { added, deleted } = uncommittedAt('assets/logo.png');

  assert.deepEqual({ added, deleted }, { added: null, deleted: null });
});

test('parseUncommitted flags a conflicted file and reads it as a modification against HEAD', () => {
  assert.deepEqual(summarized(uncommittedAt('b.txt')), {
    status: 'M',
    path: 'b.txt',
    oldPath: null,
    added: 5,
    deleted: 1,
    untracked: false,
    conflicted: true,
    repository: false,
  });
});

test('parseUncommitted reads an untracked file as added, with no old side, blobs or counts', () => {
  assert.deepEqual(uncommittedAt('notes/todo.md'), {
    status: 'A',
    path: 'notes/todo.md',
    oldPath: null,
    similarity: null,
    oldMode: '000000',
    newMode: null,
    oldBlob: null,
    newBlob: null,
    added: null,
    deleted: null,
    untracked: true,
    conflicted: false,
    repository: false,
  });
});

test('parseUncommitted reads a repository inside the work tree as untracked, without its trailing slash', () => {
  const { path, untracked, repository } = uncommittedAt('vendor/lib');

  assert.deepEqual({ path, untracked, repository }, { path: 'vendor/lib', untracked: true, repository: true });
});

test('parseUncommitted leaves out a stat-dirty unchanged file and an ignored one', () => {
  assert.deepEqual([uncommittedAt('big.txt'), uncommittedAt('build/out.tmp')], [undefined, undefined]);
});

test('parseUncommitted leaves out a listed path whose raw entry has no line counts, as its content matches HEAD', () => {
  const status = `1 MM N... 100644 100644 100644 ${'a'.repeat(40)} ${'b'.repeat(40)} f.txt\0`;
  const diffIndex = `:100644 100644 ${'a'.repeat(40)} ${zeros} M\0f.txt\0`;

  assert.deepEqual(parseUncommitted({ head: '', status, diffIndex }), { head: null, changes: [] });
});

test('parseUncommitted reads a repo without commits and without changes', () => {
  assert.deepEqual(parseUncommitted({ head: '', status: '', diffIndex: '' }), { head: null, changes: [] });
});

test('parseUncommitted keeps a path with spaces whole', () => {
  const status = `1 .M N... 100644 100644 100644 ${'a'.repeat(40)} ${'a'.repeat(40)} my notes.txt\0? new file.txt\0`;
  const diffIndex = `:100644 100644 ${'a'.repeat(40)} ${zeros} M\0my notes.txt\0` + `1\t0\tmy notes.txt\0`;

  assert.deepEqual(parseUncommitted({ head: '', status, diffIndex }).changes.map((change) => change.path), ['my notes.txt', 'new file.txt']);
});

test('parseUncommitted rejects a head that is not one full hash on a line', () => {
  for (const head of ['a1b2c3d4\n', `${'a'.repeat(40)}`, `${'a'.repeat(40)}\n${'b'.repeat(40)}\n`]) {
    assert.throws(
      () => parseUncommitted({ head, status: '', diffIndex: '' }),
      /^Error: parseUncommitted: expected HEAD's full hash on a line, got /,
      JSON.stringify(head),
    );
  }
});

test('parseUncommitted rejects a rename, ignored or header record from status', () => {
  const records = [
    `2 R. N... 100644 100644 100644 ${'a'.repeat(40)} ${'a'.repeat(40)} R100 new.txt\0old.txt\0`,
    '! build/out.tmp\0',
    '# branch.oid (initial)\0',
  ];
  for (const status of records) {
    assert.throws(
      () => parseUncommitted({ head: '', status, diffIndex: '' }),
      /^Error: parseUncommitted: expected a status record "1 …", "u …" or "\? <path>", got /,
      JSON.stringify(status),
    );
  }
});

test('parseUncommitted rejects a numstat entry without a raw entry', () => {
  const status = `1 .M N... 100644 100644 100644 ${'a'.repeat(40)} ${'a'.repeat(40)} f.txt\0`;
  const diffIndex = `:100644 100644 ${'a'.repeat(40)} ${zeros} M\0f.txt\0` + `1\t0\tf.txt\0` + `2\t0\tother.txt\0`;

  assert.throws(() => parseUncommitted({ head: '', status, diffIndex }), /^Error: parseUncommitted: expected a raw entry for "other.txt"/);
});

const rangeBase = bySubject('Rename util').hash;
const againstBase = parseUncommitted(recorded(scripted, 'uncommitted', { base: rangeBase }));
const againstBaseAt = (path) => againstBase.changes.find((change) => change.path === path);
const diffIndexEntry = (status, path) => `:100644 100644 ${'a'.repeat(40)} ${zeros} ${status}\0${path}\0`;

test('parseUncommitted against a base leaves out a file whose mode the working tree reverted to the base\'s, though HEAD changed it', () => {
  assert.deepEqual({ againstBase: againstBaseAt('README.md'), againstHead: uncommittedAt('README.md')?.path }, {
    againstBase: undefined,
    againstHead: 'README.md',
  });
});

test('parseUncommitted against a base lists a file HEAD added since the base with its counts, though status does not list it', () => {
  const { status, added, deleted } = recordedUncommitted(scripted, 'big.txt', rangeBase).change;

  assert.deepEqual({ status, added, deleted, againstHead: uncommittedAt('big.txt') }, { status: 'A', added: 4000, deleted: 0, againstHead: undefined });
});

test('parseUncommitted against a base leaves out files the base lacks and the working tree deletes', () => {
  assert.deepEqual([againstBaseAt('c.txt'), againstBaseAt('d.txt')], [undefined, undefined]);
});

test('parseUncommitted against a base flags a conflicted file', () => {
  const { status, conflicted } = againstBaseAt('b.txt');

  assert.deepEqual({ status, conflicted }, { status: 'A', conflicted: true });
});

test('parseUncommitted against a base lists the untracked files it lists against HEAD', () => {
  const untracked = (changes) => changes.filter((change) => change.untracked).map((change) => change.path);

  assert.deepEqual(untracked(againstBase.changes), untracked(parsedUncommitted.changes));
});

test('parseUncommitted against a base leaves out a touched entry without line counts that neither status nor treeDiff lists', () => {
  const diffIndex = diffIndexEntry('M', 'touched.txt');

  assert.deepEqual(parseUncommitted({ head: '', status: '', diffIndex, treeDiff: 'other.txt\0' }).changes, []);
});

test('parseUncommitted against a base leaves out an entry with line counts that neither status nor treeDiff lists, as a touched LFS file has', () => {
  const diffIndex = diffIndexEntry('M', 'model.lfs.bin') + '3\t3\tmodel.lfs.bin\0';

  assert.deepEqual(parseUncommitted({ head: '', status: '', diffIndex, treeDiff: 'other.txt\0' }).changes, []);
});

test('parseUncommitted against a base keeps a mode-only entry whose path only treeDiff lists', () => {
  const diffIndex = `:100644 100755 ${'a'.repeat(40)} ${zeros} M\0run.sh\0` + '0\t0\trun.sh\0';
  const [change] = parseUncommitted({ head: '', status: '', diffIndex, treeDiff: 'run.sh\0' }).changes;

  assert.deepEqual({ path: change.path, newMode: change.newMode, added: change.added }, { path: 'run.sh', newMode: '100755', added: 0 });
});

test('parseUncommitted rejects a treeDiff that does not end in a NUL', () => {
  assert.throws(
    () => parseUncommitted({ head: '', status: '', diffIndex: '', treeDiff: 'a.txt\0b.txt' }),
    /^Error: parseUncommitted: expected treeDiff's paths, each followed by a NUL/,
  );
});

const keptBlob = 'b'.repeat(40);
const workingBlob = 'c'.repeat(40);
const keptPair = (path, working = workingBlob) => `${keptBlob}\0${working}\0${path}\0`;
const deletedEntry = (path) => `:100644 000000 ${keptBlob} ${zeros} D\0${path}\0` + `0\t2\t${path}\0`;
const keptReply = (keptUntracked) => ({
  head: '',
  status: '? new.txt\0? notes.txt\0',
  diffIndex: deletedEntry('notes.txt'),
  treeDiff: 'notes.txt\0',
  keptUntracked,
});

test('parseUncommitted against a base leaves out an untracked file the base holds with the same blob', () => {
  assert.deepEqual(parseUncommitted(keptReply(keptPair('notes.txt', keptBlob))).changes.map((change) => change.path), ['new.txt']);
});

test('parseUncommitted against a base lists an untracked file the base holds with another blob once, as changed from the base', () => {
  const { changes } = parseUncommitted(keptReply(keptPair('notes.txt')));

  assert.deepEqual(changes, [
    {
      status: 'M',
      path: 'notes.txt',
      oldPath: null,
      similarity: null,
      oldMode: '100644',
      newMode: null,
      oldBlob: keptBlob,
      newBlob: null,
      added: null,
      deleted: null,
      untracked: true,
      conflicted: false,
      repository: false,
    },
    { ...changes[1], path: 'new.txt', status: 'A', untracked: true },
  ]);
});

test('parseUncommitted against a base without kept untracked files lists the deleted and the untracked file', () => {
  assert.deepEqual(
    parseUncommitted(keptReply('')).changes.map(({ status, path }) => `${status} ${path}`),
    ['D notes.txt', 'A new.txt', 'A notes.txt'],
  );
});

test('parseUncommitted rejects kept untracked files that are not a base blob, a working blob and a path, each ending in a NUL', () => {
  const malformedPairs = [
    keptPair('notes.txt').slice(0, -1),
    `${keptBlob}\0${workingBlob}\0`,
    `xyz\0${workingBlob}\0notes.txt\0`,
    `${keptBlob}\0\0notes.txt\0`,
  ];
  for (const keptUntracked of malformedPairs) {
    assert.throws(
      () => parseUncommitted(keptReply(keptUntracked)),
      /^Error: parseUncommitted: expected keptUntracked's base blob, working blob and path, each followed by a NUL/,
      JSON.stringify(keptUntracked),
    );
  }
});

test('parseUncommitted rejects a kept untracked file that is not both deleted from the base and untracked', () => {
  for (const path of ['new.txt', 'other.txt']) {
    assert.throws(
      () => parseUncommitted(keptReply(keptPair(path))),
      new RegExp(`^Error: parseUncommitted: expected a kept untracked file both deleted from the base and untracked, got "${path}"`),
    );
  }
});

test('parseUncommitted rejects a kept untracked file whose base blob is not the deleted file\'s', () => {
  assert.throws(
    () => parseUncommitted(keptReply(`${'d'.repeat(40)}\0${workingBlob}\0notes.txt\0`)),
    /^Error: parseUncommitted: expected the deleted file's blob as the base blob of "notes.txt"/,
  );
});

test('parseUncommitted against the website\'s newest version lists the untracked notes it kept once, as changed', () => {
  const request = website.requests.find((entry) => entry.kind === 'uncommitted' && entry.params.base !== undefined);
  const { changes } = parseUncommitted(request.reply.data);
  const { diff } = recordedUncommitted(website, 'notes.txt', request.params.base);

  assert.deepEqual(changes.map(({ status, path, untracked }) => ({ status, path, untracked })), [{ status: 'M', path: 'notes.txt', untracked: true }]);
  assert.match(diff, /^diff --git a\/notes\.txt b\/notes\.txt\n.*\n-Ask Ana about the breeds\.\n\+Ask Ana about the dog breed list\.\n$/s);
});

test('statusCount counts the scripted status records as GitCore counted the worktree, a staged move as two paths', () => {
  const ownEntry = recorded(scripted, 'worktrees', { full: false }).overview.worktrees.find((entry) => entry.path === '/fixtures/scripted');

  assert.deepEqual([statusCount(uncommitted), ownEntry.uncommitted], [16, 16]);
});

test('statusCount counts no records in an empty status', () => {
  assert.equal(statusCount({ head: '', status: '', diffIndex: '' }), 0);
});

test('statusCount rejects a status that does not end in a NUL', () => {
  assert.throws(() => statusCount({ head: '', status: '? a.txt\0? b.txt', diffIndex: '' }), /^Error: statusCount: expected output ending in a NUL/);
});

const working = (kind, path, oldPath) => {
  const params = kind === 'untrackedDiff' ? { path } : { parent: parsedUncommitted.head, path, ...(oldPath ? { oldPath } : {}) };
  return parseWorking(recorded(scripted, kind, params));
};

test('parseWorking reads a working LFS pointer with its oid and size', () => {
  assert.deepEqual(working('uncommittedDiff', 'models/hull.lfs.bin'), { size: 130, lfs: { oid: '5e6f'.repeat(16), size: 34567 } });
});

test('parseWorking reads a file past 1 KB from its size alone', () => {
  assert.deepEqual(working('untrackedDiff', 'logs/run.log'), { size: 33893, lfs: null });
});

test('parseWorking reads a small file that is not a pointer, and an empty one', () => {
  assert.deepEqual([working('untrackedDiff', 'notes/data.bin'), working('untrackedDiff', 'notes/empty.txt')], [
    { size: 4, lfs: null },
    { size: 0, lfs: null },
  ]);
});

test('parseWorking reads a deleted file and a symlink as absent', () => {
  assert.deepEqual([working('uncommittedDiff', 'c.txt'), working('untrackedDiff', 'latest.log')], [null, null]);
});

test('parseWorking rejects output without a size on its first line', () => {
  for (const output of ['12', 'twelve\n', '-1\n', '\nx']) {
    assert.throws(
      () => parseWorking({ working: output }),
      /^Error: parseWorking: expected the file's size in bytes on the first line, got /,
      JSON.stringify(output),
    );
  }
});

test('parseWorking rejects content after the size of a file past 1 KB', () => {
  assert.throws(() => parseWorking({ working: '2048\nversion' }), /^Error: parseWorking: expected no content after a size over 1024 bytes/);
});
