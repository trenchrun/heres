import { test } from 'node:test';
import assert from 'node:assert/strict';
import { changesOf, detachedHeads, refLabels, worktreeMarks, worktreeOptions } from '../js/labels.js';
import { parseLog, parseRefs, parseWorktrees } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const scripted = loadFixtures();
const refsReply = recorded(scripted, 'refs');
const { refs, head } = parseRefs(refsReply);
const worktrees = parseWorktrees(refsReply);
const withHeads = scripted.requests.find((entry) => entry.kind === 'log' && entry.params.heads !== undefined).reply.data;
const { commits } = parseLog(withHeads);
const bySubject = (subject) => commits.find((commit) => commit.subject === subject);
const marks = worktreeMarks(worktrees, '/fixtures/scripted');
const labelOf = (labels, name) => [...labels.values()].flat().find((label) => label.text === name);

test('worktreeMarks maps the branches checked out in other worktrees to their paths and locks', () => {
  assert.deepEqual(Object.fromEntries(marks.branches), {
    'refs/heads/squashed': { path: '/fixtures/squashed', locked: null },
    'refs/heads/y': { path: '/fixtures/y', locked: null },
    'refs/heads/x': { path: '/fixtures/x', locked: 'agent running' },
    'refs/heads/z': { path: '/fixtures/z', locked: null },
  });
});

test('worktreeMarks lists the other worktrees on a detached HEAD, without the stale one or the window\'s own', () => {
  assert.deepEqual(marks.detached, [{ hash: bySubject('Detached work').hash, path: '/fixtures/agent-detached', locked: null }]);
});

test('worktreeMarks from a linked worktree marks the main worktree\'s branch and not its own', () => {
  const branches = worktreeMarks(worktrees, '/fixtures/y').branches;

  assert.deepEqual([branches.has('refs/heads/main'), branches.has('refs/heads/y')], [true, false]);
});

test('worktreeMarks leaves out a bare entry and an unborn HEAD', () => {
  const other = { detached: false, locked: null, prunable: false };
  const listed = [
    { ...other, path: '/repo.git', head: null, branch: null, bare: true },
    { ...other, path: '/new', head: null, branch: 'refs/heads/new', bare: false },
  ];

  assert.deepEqual(worktreeMarks(listed, '/elsewhere'), { branches: new Map(), detached: [] });
});

test('detachedHeads lists a commit two worktrees are detached at once, in list order', () => {
  const detached = [
    { hash: 'b'.repeat(40), path: '/one', locked: null },
    { hash: 'a'.repeat(40), path: '/two', locked: null },
    { hash: 'b'.repeat(40), path: '/three', locked: '' },
  ];

  assert.deepEqual(detachedHeads({ branches: new Map(), detached }), ['b'.repeat(40), 'a'.repeat(40)]);
});

test('refLabels marks a branch checked out in another worktree with its path', () => {
  const label = labelOf(refLabels(refs, head, marks, [], git), 'y');

  assert.deepEqual(label, {
    kind: 'local',
    text: 'y',
    title: 'refs/heads/y (checked out in /fixtures/y)',
    worktree: true,
    ref: 'refs/heads/y',
    worktreePath: '/fixtures/y',
    count: null,
  });
});

test('refLabels adds the lock\'s reason to a marked branch\'s title', () => {
  assert.equal(labelOf(refLabels(refs, head, marks, [], git), 'x').title, 'refs/heads/x (checked out in /fixtures/x, locked: agent running)');
});

test('refLabels says locked in a marked branch\'s title when the lock has no reason', () => {
  const branches = new Map([['refs/heads/y', { path: '/fixtures/y', locked: '' }]]);

  assert.equal(labelOf(refLabels(refs, head, { branches, detached: [] }, [], git), 'y').title, 'refs/heads/y (checked out in /fixtures/y, locked)');
});

test('refLabels never marks the current branch', () => {
  const label = labelOf(refLabels(refs, head, worktreeMarks(worktrees, '/fixtures/y'), [], git), 'main');

  assert.deepEqual(label, {
    kind: 'current',
    text: 'main',
    title: 'refs/heads/main (HEAD)',
    worktree: false,
    ref: 'refs/heads/main',
    worktreePath: null,
    count: null,
  });
});

test('refLabels labels a detached worktree\'s commit with its folder name', () => {
  assert.deepEqual(refLabels(refs, head, marks, [], git).get(bySubject('Detached work').hash), [
    {
      kind: 'worktree',
      text: 'agent-detached',
      title: 'Detached HEAD of the worktree at /fixtures/agent-detached',
      worktree: false,
      ref: null,
      worktreePath: '/fixtures/agent-detached',
      count: null,
    },
  ]);
});

test('refLabels puts detached worktrees after HEAD and the current branch, with their locks', () => {
  const hash = 'c'.repeat(40);
  const shared = [
    { name: 'refs/tags/v2', short: 'v2', kind: 'tag', hash, current: false },
    { name: 'refs/remotes/origin/main', short: 'origin/main', kind: 'remote', hash, current: false },
    { name: 'refs/heads/side', short: 'side', kind: 'branch', hash, current: false },
    { name: 'refs/heads/main', short: 'main', kind: 'branch', hash, current: true },
  ];
  const detached = [
    { hash, path: '/work/agent-1', locked: '' },
    { hash, path: '/work/agent-2', locked: 'busy' },
  ];

  const labels = refLabels(shared, { hash, ref: 'refs/heads/main' }, { branches: new Map(), detached }, [], git).get(hash);

  assert.deepEqual(
    labels.map(({ kind, text, title }) => [kind, text, title]),
    [
      ['current', 'main', 'refs/heads/main (HEAD)'],
      ['worktree', 'agent-1', 'Detached HEAD of the worktree at /work/agent-1 (locked)'],
      ['worktree', 'agent-2', 'Detached HEAD of the worktree at /work/agent-2 (locked: busy)'],
      ['local', 'side', 'refs/heads/side'],
      ['remote', 'origin/main', 'refs/remotes/origin/main'],
      ['tag', 'v2', 'refs/tags/v2'],
    ],
  );
});

test('refLabels puts a detached worktree after the window\'s own detached HEAD', () => {
  const hash = 'd'.repeat(40);
  const detached = [{ hash, path: '/work/agent', locked: null }];

  const labels = refLabels([], { hash, ref: null }, { branches: new Map(), detached }, [], git).get(hash);

  assert.deepEqual(labels.map((label) => label.text), ['HEAD', 'agent']);
});

test('refLabels gives the scripted remote and tag labels their full ref names, without a worktree', () => {
  const labels = refLabels(refs, head, marks, [], git).get(bySubject('Delete docs').hash);

  assert.deepEqual(
    labels.map(({ text, ref, worktreePath }) => [text, ref, worktreePath]),
    [
      ['origin/main', 'refs/remotes/origin/main', null],
      ['v1.0', 'refs/tags/v1.0', null],
    ],
  );
});

test('refLabels without marks gives the scripted labels in their order, none of them marked', () => {
  const labels = refLabels(refs, head, undefined, [], git);
  const texts = (subject) => labels.get(bySubject(subject).hash).map((label) => `${label.kind} ${label.text}`);

  assert.deepEqual(
    {
      empty: texts('Empty commit'),
      deleteDocs: texts('Delete docs'),
      renameUtil: texts('Rename util'),
      detached: labels.has(bySubject('Detached work').hash),
      marked: [...labels.values()].flat().some((label) => label.worktree),
    },
    {
      empty: ['current main'],
      deleteDocs: ['remote origin/main', 'tag v1.0'],
      renameUtil: ['tag v0.1'],
      detached: false,
      marked: false,
    },
  );
});

test('refLabels labels the window\'s detached HEAD before the branches at its commit', () => {
  const hash = 'e'.repeat(40);
  const branch = { name: 'refs/heads/main', short: 'main', kind: 'branch', hash, current: false };

  assert.deepEqual(refLabels([branch], { hash, ref: null }, undefined, [], git).get(hash), [
    { kind: 'head', text: 'HEAD', title: 'HEAD (detached)', worktree: false, ref: null, worktreePath: null, count: null },
    { kind: 'local', text: 'main', title: 'refs/heads/main', worktree: false, ref: 'refs/heads/main', worktreePath: null, count: null },
  ]);
});

const { overview } = recorded(scripted, 'worktrees', { full: false });
const headOf = (path) => overview.worktrees.find((entry) => entry.path === path).head;
const clean = { head: head.hash, count: 0 };

test('changesOf marks the dirty linked worktree at its HEAD and leaves out the clean ones and the stale one', () => {
  assert.deepEqual(changesOf(overview, '/fixtures/scripted', clean), [{ hash: headOf('/fixtures/y'), path: '/fixtures/y', count: 2 }]);
});

test('changesOf counts the page\'s own worktree with its own count in place of the reply\'s', () => {
  const own = changesOf(overview, '/fixtures/scripted', { head: head.hash, count: 3 }).filter((mark) => mark.path === '/fixtures/scripted');

  assert.deepEqual(own, [{ hash: head.hash, path: '/fixtures/scripted', count: 3 }]);
});

test('changesOf from a linked worktree counts the main worktree from the reply and its own from the page', () => {
  assert.deepEqual(changesOf(overview, '/fixtures/y', { head: headOf('/fixtures/y'), count: 0 }), [
    { hash: head.hash, path: '/fixtures/scripted', count: 16 },
  ]);
});

test('changesOf leaves out a prunable entry, a failed one and an unborn HEAD', () => {
  const entry = { head: 'a'.repeat(40), uncommitted: 2, prunable: false, error: null };
  const worktrees = [
    { ...entry, path: '/gone', prunable: true },
    { ...entry, path: '/failed', error: 'fatal: not a git repository' },
    { ...entry, path: '/new', head: null },
  ];

  assert.deepEqual(changesOf({ base: null, worktrees }, '/elsewhere', { head: null, count: 0 }), []);
});

test('changesOf without an overview gives the page\'s own mark alone', () => {
  assert.deepEqual(changesOf(null, '/fixtures/y', { head: head.hash, count: 4 }), [{ hash: head.hash, path: '/fixtures/y', count: 4 }]);
});

test('refLabels labels a dirty worktree\'s HEAD with its count, before the commit\'s ref labels', () => {
  const changes = changesOf(overview, '/fixtures/scripted', clean);

  assert.deepEqual(refLabels(refs, head, marks, changes, git).get(headOf('/fixtures/y')), [
    { kind: 'changes', text: '2', title: '2 uncommitted changes in /fixtures/y', worktree: false, ref: null, worktreePath: '/fixtures/y', count: 2 },
    {
      kind: 'local',
      text: 'y',
      title: 'refs/heads/y (checked out in /fixtures/y)',
      worktree: true,
      ref: 'refs/heads/y',
      worktreePath: '/fixtures/y',
      count: null,
    },
  ]);
});

test('refLabels says change in the title of a worktree with one uncommitted change', () => {
  const changes = changesOf(overview, '/fixtures/scripted', { head: head.hash, count: 1 });

  assert.equal(labelOf(refLabels(refs, head, marks, changes, git), '1').title, '1 uncommitted change in /fixtures/scripted');
});

test('refLabels gives two dirty worktrees on one commit a label each, in list order, before HEAD', () => {
  const hash = 'f'.repeat(40);
  const changes = [
    { hash, path: '/work/one', count: 5 },
    { hash, path: '/work/two', count: 1 },
  ];

  const labels = refLabels([], { hash, ref: null }, undefined, changes, git).get(hash);

  assert.deepEqual(labels.map(({ kind, text }) => [kind, text]), [['changes', '5'], ['changes', '1'], ['head', 'HEAD']]);
});

test('worktreeOptions lists the scripted worktrees but the stale one, in list order, with the page\'s own current', () => {
  assert.deepEqual(worktreeOptions(worktrees, '/fixtures/scripted', git), {
    hidden: false,
    options: [
      { path: '/fixtures/scripted', label: 'scripted · main', current: true },
      { path: '/fixtures/agent-detached', label: 'agent-detached · detached', current: false },
      { path: '/fixtures/squashed', label: 'squashed · squashed', current: false },
      { path: '/fixtures/x', label: 'x · x · locked', current: false },
      { path: '/fixtures/y', label: 'y · y', current: false },
      { path: '/fixtures/z', label: 'z · z', current: false },
    ],
  });
});

test('worktreeOptions from a linked worktree makes it the current option', () => {
  const current = worktreeOptions(worktrees, '/fixtures/y', git).options.filter((option) => option.current);

  assert.deepEqual(current.map((option) => option.label), ['y · y']);
});

test('worktreeOptions hides the switcher of a bare main entry with one linked worktree', () => {
  const other = { detached: false, locked: null, prunable: false };
  const listed = [
    { ...other, path: '/repo.git', head: null, branch: null, bare: true },
    { ...other, path: '/work', head: 'a'.repeat(40), branch: 'refs/heads/main', bare: false },
  ];

  assert.deepEqual(worktreeOptions(listed, '/work', git), { hidden: true, options: [{ path: '/work', label: 'work · main', current: true }] });
});

test('worktreeOptions hides the switcher of a single worktree', () => {
  assert.equal(worktreeOptions(worktrees.slice(0, 1), '/fixtures/scripted', git).hidden, true);
});

test('worktreeOptions shows an unborn HEAD\'s branch', () => {
  const listed = [{ path: '/new', head: null, branch: 'refs/heads/fresh', detached: false, bare: false, locked: null, prunable: false }];

  assert.equal(worktreeOptions(listed, '/new', git).options[0].label, 'new · fresh');
});

test('refLabels titles the labels by what they are in plain words, without ref names', () => {
  const hash = 'f'.repeat(40);
  const shared = [
    { name: 'refs/heads/main', short: 'main', kind: 'branch', hash, current: true },
    { name: 'refs/heads/side', short: 'side', kind: 'branch', hash, current: false },
    { name: 'refs/heads/other', short: 'other', kind: 'branch', hash, current: false },
    { name: 'refs/remotes/origin/main', short: 'origin/main', kind: 'remote', hash, current: false },
    { name: 'refs/tags/v1', short: 'v1', kind: 'tag', hash, current: false },
  ];
  const marked = { branches: new Map([['refs/heads/side', { path: '/work/side', locked: '' }]]), detached: [{ hash, path: '/work/agent', locked: null }] };
  const changes = [{ hash, path: '/work/side', count: 2 }];

  const labels = refLabels(shared, { hash, ref: 'refs/heads/main' }, marked, changes, WORDS.plainWords).get(hash);

  assert.deepEqual(labels.map(({ kind, title }) => [kind, title]), [
    ['changes', '2 changes not saved as a version yet in /work/side'],
    ['current', 'The draft the folder is on'],
    ['worktree', 'The folder at /work/agent is on this version, not on a draft'],
    ['local', 'A draft open in /work/side, locked'],
    ['local', 'A draft'],
    ['remote', 'A draft in the online copy'],
    ['tag', 'A tag'],
  ]);
});

test('refLabels names the window\'s detached HEAD in plain words', () => {
  const hash = 'e'.repeat(40);

  assert.deepEqual(
    refLabels([], { hash, ref: null }, undefined, [], WORDS.plainWords).get(hash).map(({ text, title }) => [text, title]),
    [["The folder's version", "The folder's version, not on a draft"]],
  );
});

test('worktreeOptions marks a detached worktree in plain words', () => {
  const options = worktreeOptions(worktrees, '/fixtures/scripted', WORDS.plainWords).options;

  assert.equal(options.find((option) => option.path === '/fixtures/agent-detached').label, 'agent-detached · not on a draft');
});
