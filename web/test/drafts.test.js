import { test } from 'node:test';
import assert from 'node:assert/strict';
import { draftName, draftRows, draftWords, folderPlace, onlineDraftName } from '../js/drafts.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;

test('draftWords drops a leading worktree- and reads - and _ as spaces', () => {
  assert.deepEqual(
    [draftWords('worktree-bright-running-fox'), draftWords('new_pricing_page'), draftWords('spring-sale')],
    ['bright running fox', 'new pricing page', 'spring sale'],
  );
});

test('draftWords keeps the last / part of a name', () => {
  assert.deepEqual([draftWords('sam/feature/dark-theme'), draftWords('refs/heads/worktree-quiet-river')], ['dark theme', 'quiet river']);
});

test('draftWords keeps worktree- inside a name and a name without separators', () => {
  assert.deepEqual([draftWords('my-worktree-tools'), draftWords('footer')], ['my worktree tools', 'footer']);
});

test('draftWords returns the name itself when nothing is left', () => {
  assert.deepEqual([draftWords('worktree-'), draftWords('--'), draftWords('feature/')], ['worktree-', '--', 'feature/']);
});

test('draftName names a branch\'s draft in plain words and by its short name in git terms', () => {
  const draft = { branch: 'refs/heads/worktree-new-pricing-page', folder: null };

  assert.deepEqual([draftName(draft, plain), draftName(draft, git)], ['Draft: new pricing page', 'worktree-new-pricing-page']);
});

test('draftName keeps a branch\'s folders in git terms', () => {
  assert.equal(draftName({ branch: 'refs/heads/sam/new-footer', folder: null }, git), 'sam/new-footer');
});

test('draftName names a detached folder\'s draft by the folder, marked detached in git terms', () => {
  const draft = { branch: null, folder: 'quiet-river' };

  assert.deepEqual([draftName(draft, plain), draftName(draft, git)], ['Draft: quiet river', 'quiet-river (detached)']);
});

test('draftName prefers the branch to the folder', () => {
  assert.equal(draftName({ branch: 'refs/heads/spring-sale', folder: 'sale' }, plain), 'Draft: spring sale');
});

const online = (branch, byClaude = false, words = plain) => onlineDraftName({ ref: `refs/remotes/origin/${branch}`, byClaude }, words);

test('onlineDraftName names a cloud session\'s branch as Claude\'s, without its random ending, and by the remote branch in git terms', () => {
  assert.deepEqual(
    [online('claude/gallery-page-b306uy', true), online('claude/gallery-page-b306uy', true, git)],
    ['Draft from Claude (cloud): gallery page', 'origin/claude/gallery-page-b306uy'],
  );
});

test('onlineDraftName names any other remote branch an online draft', () => {
  assert.deepEqual([online('spring-sale'), online('spring-sale', false, git)], ['Online draft: spring sale', 'origin/spring-sale']);
});

test('onlineDraftName needs both the claude/ branch and a version by Claude to name a draft Claude\'s', () => {
  assert.deepEqual([online('claude/gallery-page-b306uy'), online('spring-sale', true)], ['Online draft: gallery page', 'Online draft: spring sale']);
});

test('onlineDraftName keeps a last word of letters alone', () => {
  assert.deepEqual(
    [online('claude/new-footer', true), online('claude/gallery-page-qwerty', true)],
    ['Draft from Claude (cloud): new footer', 'Draft from Claude (cloud): gallery page qwerty'],
  );
});

test('onlineDraftName keeps an ending that isn\'t 6 lowercase letters and digits, or isn\'t on a claude/ branch', () => {
  assert.deepEqual(
    [online('claude/plans-2026', true), online('claude/plans-B306UY', true), online('spring-sale-b306uy')],
    ['Draft from Claude (cloud): plans 2026', 'Draft from Claude (cloud): plans B306UY', 'Online draft: spring sale b306uy'],
  );
});

test('onlineDraftName keeps the ending when nothing else would be left', () => {
  assert.deepEqual(
    [online('claude/-b306uy', true), online('claude/b306uy', true)],
    ['Draft from Claude (cloud): b306uy', 'Draft from Claude (cloud): b306uy'],
  );
});

test('onlineDraftName leaves out a remote other than origin', () => {
  const draft = { ref: 'refs/remotes/upstream/claude/gallery-page-b306uy', byClaude: true };

  assert.deepEqual(
    [onlineDraftName(draft, plain), onlineDraftName(draft, git)],
    ['Draft from Claude (cloud): gallery page', 'upstream/claude/gallery-page-b306uy'],
  );
});

test('folderPlace names the main worktree by its folder in both vocabularies', () => {
  const folder = { path: '/sites/website', branch: 'refs/heads/main', main: true };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['website', 'website']);
});

test('folderPlace names a branch\'s folder by its draft', () => {
  const folder = { path: '/sites/pricing', branch: 'refs/heads/worktree-new-pricing-page', main: false };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['Draft: new pricing page', 'worktree-new-pricing-page']);
});

test('folderPlace names a detached folder by its folder\'s draft', () => {
  const folder = { path: '/sites/quiet-river', branch: null, main: false };

  assert.deepEqual([folderPlace(folder, plain), folderPlace(folder, git)], ['Draft: quiet river', 'quiet-river (detached)']);
});

const website = recorded(loadFixtures('website'), 'worktrees', { full: true }).overview;
const now = Date.UTC(2023, 10, 14, 23, 30);
const utc = { locale: 'en-US', timeZone: 'UTC' };
const rowsOf = (overview, words, options = {}, root = '/fixtures/website') => draftRows(overview, root, now, words, { ...utc, ...options }).rows;
const field = (rows, key) => Object.fromEntries(rows.map((row) => [row.path, row[key]]));
const entry = (path, changes = {}) => ({
  path,
  branch: `refs/heads/${path.split('/').at(-1)}`,
  main: false,
  head: 'c0ffee',
  comparison: { ahead: 1, behind: 0, files: 1, mergeBase: 'beef', merged: null, paths: ['a.txt'] },
  uncommitted: 0,
  lastActivity: null,
  prunable: false,
  error: null,
  ...changes,
});
const small = (...entries) => ({ base: { name: 'main' }, worktrees: [entry('/sites/website', { main: true, branch: 'refs/heads/main' }), ...entries] });

test('draftRows lists the main folder first and each draft\'s folder in the overview\'s order, titled in plain words', () => {
  assert.deepEqual(
    rowsOf(website, plain).map((row) => row.title),
    ['website', 'Draft: bright running fox', 'Draft: new pricing page', 'Draft: quiet river'],
  );
});

test('draftRows titles the drafts\' folders by their branches, or as detached, in git terms', () => {
  assert.deepEqual(
    rowsOf(website, git).map((row) => row.title),
    ['website', 'worktree-bright-running-fox', 'worktree-new-pricing-page', 'quiet-river (detached)'],
  );
});

test('draftRows labels the switcher with the shown folder\'s title', () => {
  const label = (root) => draftRows(website, root, now, plain, utc).label;

  assert.deepEqual([label('/fixtures/website'), label('/fixtures/new-pricing-page')], ['website', 'Draft: new pricing page']);
});

test('draftRows counts each folder\'s changes not saved as a version yet, in both vocabularies', () => {
  assert.deepEqual(field(rowsOf(website, plain), 'changes'), {
    '/fixtures/website': '2 changes not saved as a version yet',
    '/fixtures/bright-running-fox': '1 change not saved as a version yet',
    '/fixtures/new-pricing-page': '1 change not saved as a version yet',
    '/fixtures/quiet-river': 'No unsaved changes',
  });
  assert.equal(rowsOf(website, git)[0].changes, '2 uncommitted changes');
});

test('draftRows says the changes are unknown when the overview couldn\'t count them', () => {
  const [, row] = rowsOf(small(entry('/sites/broken', { uncommitted: null, error: 'fatal: bad object' })), plain);

  assert.equal(row.changes, 'Unsaved changes unknown');
});

test('draftRows counts the versions not yet combined into the base', () => {
  assert.deepEqual(field(rowsOf(website, plain), 'versions'), {
    '/fixtures/website': null,
    '/fixtures/bright-running-fox': null,
    '/fixtures/new-pricing-page': '2 versions not combined yet',
    '/fixtures/quiet-river': '1 version not combined yet',
  });
});

test('draftRows gives no versions without a comparison with the base', () => {
  const [, row] = rowsOf(small(entry('/sites/unborn', { comparison: null, head: null })), git);

  assert.equal(row.versions, null);
});

test('draftRows dates each folder\'s last activity in the log\'s format', () => {
  const rows = rowsOf(website, plain);

  assert.deepEqual([rows[0].activity, rows[3].activity], ['Today 23:13', 'Today 22:29']);
});

test('draftRows gives no activity when the overview has none', () => {
  assert.equal(rowsOf(small(entry('/sites/quiet')), plain)[1].activity, null);
});

test('draftRows marks the shown folder current and not openable, and the others openable', () => {
  const rows = rowsOf(website, plain, {}, '/fixtures/new-pricing-page');

  assert.deepEqual(
    rows.map((row) => [row.current, row.openable]),
    [[false, true], [false, true], [true, false], [false, true]],
  );
});

test('draftRows marks a missing folder, which can\'t be opened', () => {
  const [, row] = rowsOf(small(entry('/sites/gone', { prunable: true })), plain);

  assert.deepEqual([row.missing, row.openable], [true, false]);
});

test('draftRows marks a draft merged by content combined, without versions not yet combined', () => {
  const merged = { by: 'content', commit: 'f00d' };
  const [, row] = rowsOf(small(entry('/sites/squashed', { comparison: { ...entry('').comparison, ahead: 3, merged } })), plain);

  assert.deepEqual([row.combined, row.versions], [true, null]);
});

test('draftRows marks a draft combined when its folder\'s track in the layout was combined by a merge', () => {
  const overview = small(entry('/sites/footer'));
  const layout = {
    tracks: [{ id: 'main', combinedBy: null }, { id: 'worktree:/sites/footer', combinedBy: 'abc123' }],
    folders: new Map([['/sites/website', 'main'], ['/sites/footer', 'worktree:/sites/footer']]),
  };

  assert.deepEqual(rowsOf(overview, plain, { layout }).map((row) => row.combined), [false, true]);
});

test('draftRows doesn\'t mark a draft merged by ancestry alone combined', () => {
  assert.deepEqual(field(rowsOf(website, plain), 'combined'), {
    '/fixtures/website': false,
    '/fixtures/bright-running-fox': false,
    '/fixtures/new-pricing-page': false,
    '/fixtures/quiet-river': false,
  });
});

test('draftRows gives each folder with a status its agent\'s sentence at its place', () => {
  const statuses = new Map([
    ['/fixtures/new-pricing-page', { state: 'needsYou', since: 0, at: 0, task: null, count: 1 }],
    ['/fixtures/website', { state: 'working', since: 0, at: 0, task: null, count: 2 }],
  ]);

  assert.deepEqual(field(rowsOf(website, plain, { statuses }), 'status'), {
    '/fixtures/website': { state: 'working', text: 'Claude is working on website' },
    '/fixtures/bright-running-fox': null,
    '/fixtures/new-pricing-page': { state: 'needsYou', text: 'Claude needs you in Draft: new pricing page' },
    '/fixtures/quiet-river': null,
  });
});

test('draftRows gives no sentences without statuses', () => {
  assert.deepEqual(rowsOf(website, plain).map((row) => row.status), [null, null, null, null]);
});
