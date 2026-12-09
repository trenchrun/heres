import { test } from 'node:test';
import assert from 'node:assert/strict';
import { overviewRows } from '../js/overview.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const scripted = loadFixtures();
const { overview } = recorded(scripted, 'worktrees', { full: true });
const now = Date.UTC(2023, 10, 14, 23, 0);
const utc = { locale: 'en-US', timeZone: 'UTC' };
const rowsFrom = (edited, root = '/fixtures/scripted') => overviewRows(edited, root, now, utc, git).rows;
const rowOf = (path, root) => rowsFrom(overview, root).find((row) => row.path === path);
const editing = (path, changes) => ({
  ...overview,
  worktrees: overview.worktrees.map((entry) => (entry.path === path ? { ...entry, ...changes } : entry)),
});

test('overviewRows names the base the worktrees are compared with', () => {
  assert.equal(overviewRows(overview, '/fixtures/scripted', now, utc, git).header, 'Compared with origin/main');
});

test('overviewRows says no base branch exists when the overview has none', () => {
  const { header } = overviewRows({ ...overview, base: null }, '/fixtures/scripted', now, utc, git);

  assert.equal(header, "No base branch: origin/HEAD, main and master don't exist");
});

test('overviewRows lists a row per worktree in list order, named by folder and branch', () => {
  const names = rowsFrom(overview).map((row) => `${row.title} ${row.branch}`);

  assert.deepEqual(names, ['scripted main', 'agent-detached detached', 'squashed squashed', 'stale detached', 'x x', 'y y', 'z z']);
});

test('overviewRows marks the page\'s worktree current and not switchable, and the other live ones switchable', () => {
  const rows = rowsFrom(overview, '/fixtures/y');

  assert.deepEqual(
    rows.filter((row) => row.path !== '/fixtures/stale').map((row) => [row.title, row.current, row.switchable]),
    [
      ['scripted', false, true],
      ['agent-detached', false, true],
      ['squashed', false, true],
      ['x', false, true],
      ['y', true, false],
      ['z', false, true],
    ],
  );
});

test('overviewRows notes a content-merged worktree\'s merging commit and gone upstream', () => {
  assert.deepEqual(rowOf('/fixtures/squashed').notes, ['Its changes are in origin/main (c3cd145a)', 'Upstream gone']);
});

test('overviewRows gives a worktree with a remove hint an enabled Remove, its HEAD and no copy hint', () => {
  const row = rowOf('/fixtures/squashed');

  assert.deepEqual([row.remove, row.head, row.hints], [
    { enabled: true, reason: null, missing: false },
    'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77',
    [],
  ]);
});

test('overviewRows gives a worktree with a prune hint a Remove of its missing folder\'s record', () => {
  const row = rowOf('/fixtures/stale');

  assert.deepEqual([row.remove, row.hints], [{ enabled: true, reason: null, missing: true }, []]);
});

test('overviewRows keeps a locked worktree\'s unlock command as a copy hint, without a Remove', () => {
  const unlock = { kind: 'unlock', command: "git -C '/fixtures/scripted/.git' worktree unlock '/fixtures/x'" };
  const row = rowsFrom(editing('/fixtures/x', { hints: [unlock] })).find((entry) => entry.path === '/fixtures/x');

  assert.deepEqual([row.remove, row.hints], [null, [{ label: 'Copy unlock command', command: unlock.command }]]);
});

test('overviewRows gives worktrees without a remove or prune hint no Remove', () => {
  const without = rowsFrom(overview).filter((row) => row.remove === null).map((row) => row.title);

  assert.deepEqual(without, ['scripted', 'agent-detached', 'x', 'y', 'z']);
});

test('overviewRows disables the page\'s own worktree\'s Remove, saying to switch first', () => {
  assert.deepEqual(rowOf('/fixtures/squashed', '/fixtures/squashed').remove, {
    enabled: false,
    reason: 'Switch to another worktree to remove this one.',
    missing: false,
  });
});

test('overviewRows disables every Remove while an action runs, with its reason', () => {
  const busy = 'A fetch is running.';
  const rows = overviewRows(overview, '/fixtures/scripted', now, { ...utc, busy }, git).rows;
  const removes = rows.filter((row) => row.remove !== null).map((row) => row.remove);

  assert.deepEqual(removes, [
    { enabled: false, reason: busy, missing: false },
    { enabled: false, reason: busy, missing: true },
  ]);
});

test('overviewRows notes a worktree merged by ancestry as having all its commits in the base', () => {
  const comparison = { ...overview.worktrees[6].comparison, merged: { by: 'ancestry' } };
  const row = rowsFrom(editing('/fixtures/z', { comparison, overlaps: [] })).find((entry) => entry.path === '/fixtures/z');

  assert.deepEqual(row.notes, ['All its commits are in origin/main', 'Upstream gone']);
});

test('overviewRows notes a locked worktree\'s reason before its overlaps', () => {
  assert.deepEqual(rowOf('/fixtures/x').notes, ['Locked: agent running', 'Shares x.txt, y.txt with y']);
});

test('overviewRows notes a worktree locked without a reason as Locked', () => {
  const row = rowsFrom(editing('/fixtures/x', { locked: '', overlaps: [] })).find((entry) => entry.path === '/fixtures/x');

  assert.deepEqual(row.notes, ['Locked']);
});

test('overviewRows makes a prunable worktree neither switchable nor reviewable, and notes its missing folder', () => {
  const row = rowOf('/fixtures/stale');

  assert.deepEqual([row.switchable, row.reviewable, row.notes], [false, false, ['Folder missing']]);
});

test('overviewRows notes each overlap on both worktrees, naming the other one and the shared paths', () => {
  assert.deepEqual([rowOf('/fixtures/y').notes, rowOf('/fixtures/z').notes], [
    ['Shares src/app/main.txt with scripted', 'Shares x.txt, y.txt with x', 'Shares src/app/main.txt with z'],
    ['Upstream gone', 'Shares src/app/main.txt with scripted', 'Shares src/app/main.txt with y'],
  ]);
});

test('overviewRows names an overlap\'s first 5 shared paths and counts the rest', () => {
  const paths = ['a.txt', 'b.txt', 'c.txt', 'd.txt', 'e.txt', 'f.txt', 'g.txt'];
  const row = rowsFrom(editing('/fixtures/x', { overlaps: [{ path: '/fixtures/y', paths }] })).find((entry) => entry.path === '/fixtures/x');

  assert.equal(row.notes.at(-1), 'Shares a.txt, b.txt, c.txt, d.txt, e.txt and 2 more with y');
});

test('overviewRows shows a dirty worktree\'s counts against the base, its uncommitted count and last activity', () => {
  assert.equal(rowOf('/fixtures/y').stats, '↑3 ↓4 · 4 files · 2 uncommitted · Today 22:27');
});

test('overviewRows shows a clean worktree as clean, and one changed file in the singular', () => {
  assert.equal(rowOf('/fixtures/squashed').stats, '↑1 ↓3 · 1 file · clean · Today 22:38');
});

test('overviewRows shows only the uncommitted count and activity without a comparison, as for unrelated histories', () => {
  const comparison = { ahead: 2, behind: 5, mergeBase: null, files: 0, paths: [], merged: null };
  const row = rowsFrom(editing('/fixtures/z', { comparison, overlaps: [] })).find((entry) => entry.path === '/fixtures/z');

  assert.deepEqual([row.stats, row.reviewable], ['clean · Today 22:37', false]);
});

test('overviewRows keeps a worktree\'s description and makes it reviewable once it has a merge base', () => {
  const row = rowOf('/fixtures/y');

  assert.deepEqual([row.description, row.reviewable], ['Merges x into y and y into x.', true]);
});

test('overviewRows names an unborn HEAD as having no commits yet', () => {
  const unborn = { head: null, comparison: null, lastActivity: null, overlaps: [] };
  const row = rowsFrom(editing('/fixtures/z', unborn)).find((entry) => entry.path === '/fixtures/z');

  assert.deepEqual([row.branch, row.stats, row.reviewable], ['no commits yet', 'clean', false]);
});

test('overviewRows keeps a failed worktree\'s message and leaves it unreviewable', () => {
  const error = 'fatal: unable to read tree (c7effeb59648ac211da42051d012c0a2197e9252)';
  const failed = { uncommitted: null, comparison: null, lastActivity: null, overlaps: [], error };
  const row = rowsFrom(editing('/fixtures/z', failed)).find((entry) => entry.path === '/fixtures/z');

  assert.deepEqual([row.error, row.reviewable, row.switchable], [error, false, true]);
});

test('overviewRows gives each row its worktree\'s agent state, and none to worktrees without a session', () => {
  const status = (state) => ({ state, since: 0, at: 0, task: null, count: 1 });
  const statuses = new Map([
    ['/fixtures/scripted', status('needsYou')],
    ['/fixtures/agent-detached', status('working')],
    ['/fixtures/x', status('done')],
    ['/fixtures/y', { ...status('idle'), count: 2 }],
  ]);

  const agents = overviewRows(overview, '/fixtures/scripted', now, { ...utc, statuses }, git).rows.map(({ path, agent }) => [path, agent]);

  assert.deepEqual(agents, [
    ['/fixtures/scripted', { state: 'needsYou', text: 'needs you' }],
    ['/fixtures/agent-detached', { state: 'working', text: 'working' }],
    ['/fixtures/squashed', null],
    ['/fixtures/stale', null],
    ['/fixtures/x', { state: 'done', text: 'done' }],
    ['/fixtures/y', { state: 'idle', text: 'idle' }],
    ['/fixtures/z', null],
  ]);
});

test('overviewRows gives no row an agent state without statuses', () => {
  assert.ok(rowsFrom(overview).every((row) => row.agent === null));
});

test('overviewRows words the header, branches, stats, notes and Remove in plain words', () => {
  const plain = (edited, root = '/fixtures/scripted') => overviewRows(edited, root, now, utc, WORDS.plainWords);
  const rowIn = (shown, path) => shown.rows.find((row) => row.path === path);
  const ancestry = { ...overview.worktrees[6].comparison, merged: { by: 'ancestry' } };
  const shown = plain(overview, '/fixtures/squashed');
  const unborn = rowIn(plain(editing('/fixtures/z', { head: null, comparison: null, lastActivity: null, overlaps: [] })), '/fixtures/z');

  assert.deepEqual(
    {
      noBase: plain({ ...overview, base: null }).header,
      detached: rowIn(shown, '/fixtures/agent-detached').branch,
      unborn: [unborn.branch, unborn.stats],
      dirty: rowIn(shown, '/fixtures/y').stats,
      squashed: [rowIn(shown, '/fixtures/squashed').notes, rowIn(shown, '/fixtures/squashed').remove.reason],
      ancestry: rowIn(plain(editing('/fixtures/z', { comparison: ancestry, overlaps: [] })), '/fixtures/z').notes,
    },
    {
      noBase: "No main draft: there's no main or master draft, and the online copy names none",
      detached: 'not on a draft',
      unborn: ['no versions yet', 'all saved'],
      dirty: '↑3 ↓4 · 4 files · 2 not saved · Today 22:27',
      squashed: [['Its changes are in origin/main', 'Its online copy is gone'], "Open another draft's folder to remove this one."],
      ancestry: ['All its versions are combined into origin/main', 'Its online copy is gone'],
    },
  );
});
