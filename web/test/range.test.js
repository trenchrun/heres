import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseChanges, parseLog, parseRefs, parseUncommitted } from '../js/parse.js';
import { rangeSummary, rangeToggle } from '../js/range.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const scripted = loadFixtures();
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const bySubject = (subject) => commits.find((commit) => commit.subject === subject).hash;
const { refs } = parseRefs(recorded(scripted, 'refs'));
const base = bySubject('Rename util');
const tip = bySubject('Empty commit');
const rangeLog = (params) => parseLog({ ...recorded(scripted, 'log', { scope: 'range', ...params }), limit: 50000 });

const A = 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678';
const B = 'ffee0011223344556677889900aabbccddeeff00';
const PREFIXES = { branch: 'refs/heads/', remote: 'refs/remotes/', tag: 'refs/tags/' };
const ref = (kind, short, hash, current = false) => ({ name: PREFIXES[kind] + short, short, kind, hash, current });
const file = (fields = {}) => ({ path: 'f', untracked: false, conflicted: false, ...fields });
const toggle = (fields = {}) => rangeToggle({ base: A, head: B, refs: [], count: 2, truncated: false, ...fields }, git);
const counts = (fields = {}) => rangeSummary({ base: A, head: B, refs: [], count: 2, truncated: false, changes: [file()], ...fields }, git).counts;

test('rangeToggle names the recorded commit range by the tag at its base and the branch at its head', () => {
  assert.equal(rangeToggle({ base, head: tip, refs, count: null, truncated: false }, git).label, 'v0.1 → main');
});

test('rangeToggle names the head of the recorded working-tree range the working tree', () => {
  assert.equal(rangeToggle({ base, head: null, refs, count: null, truncated: false }, git).label, 'v0.1 → working tree');
});

test('rangeToggle names an end without refs by its short hash', () => {
  assert.equal(toggle({ refs: [ref('tag', 'v1', A)] }).label, 'v1 → ffee0011');
});

test('rangeToggle names an end with a branch and a tag by the branch', () => {
  assert.equal(toggle({ refs: [ref('tag', 'v1', B), ref('branch', 'topic', B)] }).label, 'a1b2c3d4 → topic');
});

test('rangeToggle badges the recorded range\'s commit count, nothing while it loads and a plus when truncated', () => {
  const badge = (count, truncated) => toggle({ count, truncated }).badge;

  assert.deepEqual([badge(rangeLog({ base, head: tip }).commits.length, false), badge(null, false), badge(50000, true)], ['15', '', '50,000+']);
});

test('rangeSummary lists every ref at each end, the checked-out branch first, then branches, remote branches and tags', () => {
  const atA = [ref('tag', 'v1', A), ref('remote', 'origin/main', A), ref('branch', 'topic', A), ref('branch', 'main', A, true)];
  const summary = rangeSummary({ base: A, head: B, refs: atA, count: 2, truncated: false, changes: [] }, git);

  assert.equal(summary.ends, 'From a1b2c3d4 (main, topic, origin/main, v1) to ffee0011');
});

test('rangeSummary runs the recorded working-tree range from its base to the working tree', () => {
  assert.equal(rangeSummary({ base, head: null, refs, count: null, truncated: false, changes: null }, git).ends, 'From 16c33b17 (v0.1) to the working tree');
});

test('rangeSummary counts the recorded commit range\'s commits and changed files', () => {
  const changes = parseChanges(recorded(scripted, 'changes', { hash: tip, parent: base }));
  const count = rangeLog({ base, head: tip }).commits.length;
  const summary = rangeSummary({ base, head: tip, refs, count, truncated: false, changes }, git);

  assert.equal(summary.counts, '15 commits · 11 changed files');
});

test('rangeSummary counts the recorded working-tree range\'s untracked and conflicted files', () => {
  const { changes } = parseUncommitted(recorded(scripted, 'uncommitted', { base }));
  const summary = rangeSummary({ base, head: null, refs, count: rangeLog({ base }).commits.length, truncated: false, changes }, git);

  assert.equal(summary.counts, '15 commits · 14 changed files · 6 untracked · 1 conflicted');
});

test('rangeSummary counts one commit and one changed file in the singular', () => {
  assert.equal(counts({ count: 1 }), '1 commit · 1 changed file');
});

test('rangeSummary says there are no changes in place of the file count', () => {
  assert.equal(counts({ count: 0, changes: [] }), '0 commits · No changes');
});

test('rangeSummary counts a truncated log as more than its commits', () => {
  assert.equal(counts({ count: 50000, truncated: true }), 'More than 50,000 commits · 1 changed file');
});

test('rangeSummary leaves out the counts still loading', () => {
  assert.deepEqual([counts({ count: null }), counts({ changes: null }), counts({ count: null, changes: null })], ['1 changed file', '2 commits', '']);
});

test('rangeToggle and rangeSummary run to the working tree in plain words, counting versions', () => {
  const facts = { base: A, head: null, refs: [], count: 3, truncated: false };
  const plain = WORDS.plainWords;
  const shown = rangeToggle(facts, plain);
  const summary = rangeSummary({ ...facts, changes: [file(), file({ untracked: true })] }, plain);

  assert.deepEqual(
    [shown.label, shown.title, summary.ends, summary.counts],
    [
      "a1b2c3d4 → the folder's files now",
      `From ${A} to the folder's files now`,
      "From a1b2c3d4 to the folder's files now",
      '3 versions · 2 changed files · 1 new',
    ],
  );
});

test('rangeSummary counts one version, and more than a truncated log\'s, in plain words', () => {
  const plain = (count, truncated) => rangeSummary({ base: A, head: B, refs: [], count, truncated, changes: null }, WORDS.plainWords).counts;

  assert.deepEqual([plain(1, false), plain(50000, true)], ['1 version', 'More than 50,000 versions']);
});
