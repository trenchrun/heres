import { test } from 'node:test';
import assert from 'node:assert/strict';
import { followUncommitted, toggleState, uncommittedSummary } from '../js/uncommitted.js';
import { WORDS } from '../js/words.js';

const HEAD = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
const OTHER = 'ffee0011223344556677889900aabbccddeeff00';
const loadAfter = (fields = {}) => ({ enabled: true, mode: false, previousCount: 0, count: 2, selected: HEAD, head: HEAD, ...fields });
const git = WORDS.gitTerms;
const tracked = (fields = {}) => ({ path: 'f', untracked: false, conflicted: false, ...fields });

test('followUncommitted turns the mode on when changes appear while HEAD is selected', () => {
  assert.equal(followUncommitted(loadAfter()), true);
});

test('followUncommitted turns the mode on when changes appear in a repo without commits and nothing selected', () => {
  assert.equal(followUncommitted(loadAfter({ selected: null, head: null })), true);
});

test('followUncommitted keeps the mode off on the window\'s first load', () => {
  assert.equal(followUncommitted(loadAfter({ previousCount: null })), false);
});

test('followUncommitted leaves the mode as it is when it is already on', () => {
  assert.equal(followUncommitted(loadAfter({ mode: true })), false);
});

test('followUncommitted keeps the mode off when another commit is selected', () => {
  assert.equal(followUncommitted(loadAfter({ selected: OTHER })), false);
});

test('followUncommitted keeps the mode off when Follow HEAD is off', () => {
  assert.equal(followUncommitted(loadAfter({ enabled: false })), false);
});

test('followUncommitted keeps the mode off when changes only change in number', () => {
  assert.equal(followUncommitted(loadAfter({ previousCount: 1, count: 3 })), false);
});

test('followUncommitted keeps the mode off while there are still no changes', () => {
  assert.equal(followUncommitted(loadAfter({ count: 0 })), false);
});

test('uncommittedSummary compares with HEAD on its branch', () => {
  assert.equal(uncommittedSummary({ head: HEAD, branch: 'main', changes: [] }, git).base, 'Compared with HEAD a1b2c3d4 on main');
});

test('uncommittedSummary compares with a detached HEAD', () => {
  assert.equal(uncommittedSummary({ head: HEAD, branch: null, changes: [] }, git).base, 'Compared with HEAD a1b2c3d4, detached');
});

test('uncommittedSummary compares with an empty tree in a repo without commits', () => {
  assert.equal(uncommittedSummary({ head: null, branch: 'main', changes: [] }, git).base, 'Compared with an empty tree: no commits yet');
});

test('uncommittedSummary counts changed files with their untracked and conflicted ones', () => {
  const changes = [tracked(), tracked({ conflicted: true }), tracked({ untracked: true })];

  assert.equal(uncommittedSummary({ head: HEAD, branch: 'main', changes }, git).counts, '3 changed files · 1 untracked · 1 conflicted');
});

test('uncommittedSummary leaves out zero counts and counts one file in the singular', () => {
  const counts = (changes) => uncommittedSummary({ head: HEAD, branch: 'main', changes }, git).counts;

  assert.deepEqual(
    [counts([tracked()]), counts([tracked({ untracked: true }), tracked({ untracked: true })])],
    ['1 changed file', '2 changed files · 2 untracked'],
  );
});

test('uncommittedSummary says when there are no uncommitted changes', () => {
  assert.equal(uncommittedSummary({ head: HEAD, branch: 'main', changes: [] }, git).counts, 'No uncommitted changes');
});

test('toggleState shows the file count as the badge and in the title', () => {
  assert.deepEqual(toggleState({ changes: [tracked(), tracked(), tracked()], error: null }, git), {
    badge: '3',
    title: '3 uncommitted changes',
    warning: false,
  });
});

test('toggleState counts one change in the singular', () => {
  assert.equal(toggleState({ changes: [tracked()], error: null }, git).title, '1 uncommitted change');
});

test('toggleState shows no badge without changes', () => {
  assert.deepEqual(toggleState({ changes: [], error: null }, git), { badge: '', title: 'No uncommitted changes', warning: false });
});

test('toggleState shows no badge and a plain title before the first load', () => {
  assert.deepEqual(toggleState({ changes: null, error: null }, git), { badge: '', title: 'Uncommitted changes', warning: false });
});

test('toggleState warns with the error\'s message when the changes can\'t be read', () => {
  const error = Object.assign(new Error('Git took too long and was stopped.'), { code: 'timeout' });

  assert.deepEqual(toggleState({ changes: [tracked()], error }, git), { badge: '', title: 'Git took too long and was stopped.', warning: true });
});

test('uncommittedSummary in plain words names the draft and new files, without a hash', () => {
  const plain = WORDS.plainWords;
  const summary = uncommittedSummary({ head: HEAD, branch: 'main', changes: [tracked(), tracked({ untracked: true })] }, plain);

  assert.deepEqual(
    [summary, uncommittedSummary({ head: HEAD, branch: null, changes: [] }, plain)],
    [
      { base: 'Compared with the latest version on main', counts: '2 changed files · 1 new' },
      { base: 'Compared with the version the folder is on, not on a draft', counts: 'No unsaved changes' },
    ],
  );
});

test('toggleState in plain words counts the changes not saved as a version yet', () => {
  assert.equal(toggleState({ changes: [tracked(), tracked(), tracked()], error: null }, WORDS.plainWords).title, '3 changes not saved as a version yet');
});

test('uncommittedSummary compares with the version Heres kept, by its date, in both vocabularies', () => {
  const now = Date.UTC(2026, 11, 14, 18, 0);
  const kept = { hash: OTHER, time: Date.UTC(2026, 11, 14, 17, 5) / 1000 };
  const base = (words) => uncommittedSummary({ head: HEAD, branch: 'main', changes: [], kept, now, timeZone: 'UTC' }, words).base;

  assert.deepEqual(
    [base(git), base(WORDS.plainWords)],
    ['Compared with Heres\' version ffee0011 from Today 17:05', 'Compared with the version Heres kept Today 17:05'],
  );
});
