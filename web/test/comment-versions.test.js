import { test } from 'node:test';
import assert from 'node:assert/strict';
import { commentVersion, fromText, olderComments, placeVersion } from '../js/comment-versions.js';
import { WORDS } from '../js/words.js';

const hash = (letter) => letter.repeat(40);
// a ← b ← c ← d (HEAD), and a ← x on another branch; m merges d and x
const PARENTS = new Map([
  [hash('a'), []],
  [hash('b'), [hash('a')]],
  [hash('c'), [hash('b')]],
  [hash('d'), [hash('c')]],
  [hash('x'), [hash('a')]],
  [hash('m'), [hash('d'), hash('x')]],
]);
const history = { head: hash('d'), parentsOf: (commit) => PARENTS.get(commit) };
const onCommit = (letter) => ({ kind: 'commit', hash: hash(letter), parent: PARENTS.get(hash(letter))[0], firstParent: PARENTS.get(hash(letter))[0] });
const uncommitted = { kind: 'uncommitted' };

const comment = (key, fields) => ({ key, number: null, file: 'f.md', quote: 'The town', side: 'new', text: 'Fix this.', reply: null, ...fields });
const on = (key, letter, fields = {}) => comment(key, { commit: hash(letter), ...fields });
const keys = (comments) => comments.map(({ key }) => key);

test('a comment\'s version is its commit, a range\'s head, or the working tree on its head', () => {
  assert.deepEqual(commentVersion(on(1, 'b')), { commit: hash('b') });
  assert.deepEqual(commentVersion(on(1, 'c', { base: hash('a') })), { commit: hash('c') });
  assert.deepEqual(commentVersion(comment(1, { uncommitted: true, head: hash('d') })), { workingTree: true, head: hash('d') });
  assert.deepEqual(commentVersion(comment(1, { base: hash('a'), uncommitted: true })), { workingTree: true, head: null });
});

test('what\'s shown is a commit against its first parent, a range\'s head, or the working tree on HEAD; a merge against another parent is none', () => {
  assert.deepEqual(placeVersion(onCommit('c'), hash('d')), { commit: hash('c') });
  assert.deepEqual(placeVersion({ ...onCommit('m'), parent: hash('x') }, hash('d')), null);
  assert.deepEqual(placeVersion({ kind: 'range', base: hash('a'), head: hash('c') }, hash('d')), { commit: hash('c') });
  assert.deepEqual(placeVersion({ kind: 'range', base: hash('a'), head: null }, hash('d')), { workingTree: true, head: hash('d') });
  assert.deepEqual(placeVersion(uncommitted, null), { workingTree: true, head: null });
  assert.equal(placeVersion(null, hash('d')), null);
});

test('a commit\'s comment shows on the commits that descend from it, not on itself, its ancestors or another branch', () => {
  const comments = [on(1, 'b')];

  assert.deepEqual(keys(olderComments(comments, onCommit('c'), history)), [1]);
  assert.deepEqual(keys(olderComments(comments, onCommit('d'), history)), [1]);
  assert.deepEqual(keys(olderComments([on(1, 'b', { base: hash('a') })], onCommit('b'), history)), []);
  assert.deepEqual(keys(olderComments(comments, onCommit('a'), history)), []);
  assert.deepEqual(keys(olderComments(comments, onCommit('x'), history)), []);
});

test('a merge shows a comment it reaches through its second parent', () => {
  assert.deepEqual(keys(olderComments([on(1, 'x')], onCommit('m'), history)), [1]);
});

test('a merge shown against another parent shows no older comments', () => {
  assert.deepEqual(olderComments([on(1, 'b')], { ...onCommit('m'), parent: hash('x') }, history), []);
});

test('the working tree shows the comments on HEAD and its ancestors, not on another branch', () => {
  const comments = [on(1, 'd'), on(2, 'a'), on(3, 'x')];

  assert.deepEqual(keys(olderComments(comments, uncommitted, history)), [1, 2]);
  assert.deepEqual(keys(olderComments(comments, { kind: 'range', base: hash('a'), head: null }, history)), [1, 2]);
});

test('a working-tree comment shows on the commit made on its head, not on its head itself or on the working tree', () => {
  const unsaved = comment(1, { uncommitted: true, head: hash('c') });

  assert.deepEqual(keys(olderComments([unsaved], onCommit('d'), history)), [1]);
  assert.deepEqual(keys(olderComments([unsaved], onCommit('c'), history)), []);
  assert.deepEqual(keys(olderComments([unsaved], { kind: 'range', base: hash('a'), head: null }, history)), []);
});

test('a working-tree comment without head shows nowhere else', () => {
  assert.deepEqual(olderComments([comment(1, { uncommitted: true })], onCommit('d'), history), []);
});

test('a commit outside the loaded history ends the walk', () => {
  const partial = { head: hash('d'), parentsOf: (commit) => (commit === hash('b') ? undefined : PARENTS.get(commit)) };

  assert.deepEqual(keys(olderComments([on(1, 'b'), on(2, 'a')], onCommit('d'), partial)), [1]);
  assert.deepEqual(keys(olderComments([on(1, 'c')], uncommitted, { head: hash('d'), parentsOf: () => undefined })), []);
  assert.deepEqual(keys(olderComments([on(1, 'd')], uncommitted, { head: hash('d'), parentsOf: () => undefined })), [1]);
});

test('the working tree without HEAD shows no older comments', () => {
  assert.deepEqual(olderComments([on(1, 'd')], uncommitted, { head: null, parentsOf: history.parentsOf }), []);
});

test('comments without a quote or an element are left out', () => {
  const element = { path: 'body > h1', html: '<h1>' };
  const comments = [on(1, 'b', { quote: undefined }), on(2, 'b', { quote: undefined, page: '/', element }), on(3, 'b', { quote: undefined, page: '/' })];

  assert.deepEqual(keys(olderComments(comments, onCommit('d'), history)), [2]);
});

test('comments on what\'s shown are left out, as they show there already', () => {
  const comments = [on(1, 'd'), comment(2, { uncommitted: true, head: hash('d') }), on(3, 'c')];

  assert.deepEqual(keys(olderComments(comments, onCommit('d'), history)), [3]);
  assert.deepEqual(keys(olderComments(comments, uncommitted, history)), [1, 3]);
});

test('older comments come in step order: sent ones by number, then drafts in the order written', () => {
  const comments = [on(4, 'a'), on(1, 'b', { number: 2 }), on(2, 'c'), on(3, 'b', { number: 1 })];

  assert.deepEqual(keys(olderComments(comments, uncommitted, history)), [3, 1, 2, 4]);
});

test('a card names the version its comment came from: its short hash in git terms, its subject in plain words', () => {
  const subjectOf = (commit) => (commit === hash('b') ? 'Tighten the opening' : undefined);

  assert.equal(fromText(on(1, 'b'), subjectOf, WORDS.gitTerms), `From your review of ${'b'.repeat(8)}`);
  assert.equal(fromText(on(1, 'b'), subjectOf, WORDS.plainWords), 'From your review of “Tighten the opening”');
  assert.equal(fromText(on(1, 'c'), subjectOf, WORDS.plainWords), `From your review of “${'c'.repeat(8)}”`);
});

test('a working-tree comment\'s card names the uncommitted changes, in each vocabulary', () => {
  const unsaved = comment(1, { uncommitted: true, head: hash('c') });

  assert.equal(fromText(unsaved, () => undefined, WORDS.gitTerms), 'From your review of the uncommitted changes');
  assert.equal(fromText(unsaved, () => undefined, WORDS.plainWords), 'From your review of your changes not saved as a version yet');
});
