import { test } from 'node:test';
import assert from 'node:assert/strict';
import { detachedHeads, refLabels, worktreeMarks, worktreeOptions } from '../js/labels.js';
import { parseLog, parseRefs, parseWorktrees } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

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
    'refs/heads/y': { path: '/fixtures/y', locked: null },
    'refs/heads/x': { path: '/fixtures/x', locked: 'agent running' },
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
  const label = labelOf(refLabels(refs, head, marks), 'y');

  assert.deepEqual(label, { kind: 'local', text: 'y', title: 'refs/heads/y (checked out in /fixtures/y)', worktree: true });
});

test('refLabels adds the lock\'s reason to a marked branch\'s title', () => {
  assert.equal(labelOf(refLabels(refs, head, marks), 'x').title, 'refs/heads/x (checked out in /fixtures/x, locked: agent running)');
});

test('refLabels says locked in a marked branch\'s title when the lock has no reason', () => {
  const branches = new Map([['refs/heads/y', { path: '/fixtures/y', locked: '' }]]);

  assert.equal(labelOf(refLabels(refs, head, { branches, detached: [] }), 'y').title, 'refs/heads/y (checked out in /fixtures/y, locked)');
});

test('refLabels never marks the current branch', () => {
  const label = labelOf(refLabels(refs, head, worktreeMarks(worktrees, '/fixtures/y')), 'main');

  assert.deepEqual(label, { kind: 'current', text: 'main', title: 'refs/heads/main (HEAD)', worktree: false });
});

test('refLabels labels a detached worktree\'s commit with its folder name', () => {
  assert.deepEqual(refLabels(refs, head, marks).get(bySubject('Detached work').hash), [
    { kind: 'worktree', text: 'agent-detached', title: 'Detached HEAD of the worktree at /fixtures/agent-detached', worktree: false },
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

  const labels = refLabels(shared, { hash, ref: 'refs/heads/main' }, { branches: new Map(), detached }).get(hash);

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

  const labels = refLabels([], { hash, ref: null }, { branches: new Map(), detached }).get(hash);

  assert.deepEqual(labels.map((label) => label.text), ['HEAD', 'agent']);
});

test('refLabels without marks gives the scripted labels in their order, none of them marked', () => {
  const labels = refLabels(refs, head);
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

  assert.deepEqual(refLabels([branch], { hash, ref: null }).get(hash), [
    { kind: 'head', text: 'HEAD', title: 'HEAD (detached)', worktree: false },
    { kind: 'local', text: 'main', title: 'refs/heads/main', worktree: false },
  ]);
});

test('worktreeOptions lists the scripted worktrees but the stale one, in list order, with the page\'s own current', () => {
  assert.deepEqual(worktreeOptions(worktrees, '/fixtures/scripted'), {
    hidden: false,
    options: [
      { path: '/fixtures/scripted', label: 'scripted · main', current: true },
      { path: '/fixtures/agent-detached', label: 'agent-detached · detached', current: false },
      { path: '/fixtures/x', label: 'x · x · locked', current: false },
      { path: '/fixtures/y', label: 'y · y', current: false },
    ],
  });
});

test('worktreeOptions from a linked worktree makes it the current option', () => {
  const current = worktreeOptions(worktrees, '/fixtures/y').options.filter((option) => option.current);

  assert.deepEqual(current.map((option) => option.label), ['y · y']);
});

test('worktreeOptions hides the switcher of a bare main entry with one linked worktree', () => {
  const other = { detached: false, locked: null, prunable: false };
  const listed = [
    { ...other, path: '/repo.git', head: null, branch: null, bare: true },
    { ...other, path: '/work', head: 'a'.repeat(40), branch: 'refs/heads/main', bare: false },
  ];

  assert.deepEqual(worktreeOptions(listed, '/work'), { hidden: true, options: [{ path: '/work', label: 'work · main', current: true }] });
});

test('worktreeOptions hides the switcher of a single worktree', () => {
  assert.equal(worktreeOptions(worktrees.slice(0, 1), '/fixtures/scripted').hidden, true);
});

test('worktreeOptions shows an unborn HEAD\'s branch', () => {
  const listed = [{ path: '/new', head: null, branch: 'refs/heads/fresh', detached: false, bare: false, locked: null, prunable: false }];

  assert.equal(worktreeOptions(listed, '/new').options[0].label, 'new · fresh');
});

test('worktreeOptions ends each label with its worktree\'s agent state, leaving worktrees without a status as they are', () => {
  const status = (state) => ({ state, since: 0, at: 0, task: null, count: 1 });
  const statuses = new Map([
    ['/fixtures/scripted', status('needsYou')],
    ['/fixtures/agent-detached', status('working')],
    ['/fixtures/x', status('done')],
  ]);

  assert.deepEqual(worktreeOptions(worktrees, '/fixtures/scripted', statuses).options.map((option) => option.label), [
    'scripted · main · needs you',
    'agent-detached · detached · working',
    'x · x · locked · done',
    'y · y',
  ]);
});

test('worktreeOptions ends a label with idle', () => {
  const statuses = new Map([['/fixtures/y', { state: 'idle', since: 0, at: 0, task: null, count: 2 }]]);

  assert.equal(worktreeOptions(worktrees, '/fixtures/scripted', statuses).options.at(-1).label, 'y · y · idle');
});
