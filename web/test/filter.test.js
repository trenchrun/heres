import { test } from 'node:test';
import assert from 'node:assert/strict';
import { filterCommits, scopeOptions } from '../js/filter.js';
import { parseRefs } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const commits = [
  { hash: 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678', author: 'Ada Lovelace', email: 'ada@example.com', subject: 'Add the engine' },
  { hash: 'ffee0011223344556677889900aabbccddeeff00', author: 'Grace Hopper', email: 'grace@navy.example', subject: 'Fix the compiler' },
  { hash: '0123456789abcdef0123456789abcdef01234567', author: 'Alan Turing', email: 'alan@example.org', subject: 'Café ☕ for the machine' },
];

test('filterCommits matches the subject ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'fix THE'), [1]);
});

test('filterCommits matches the author name ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'hopper'), [1]);
});

test('filterCommits matches the author email ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'EXAMPLE.ORG'), [2]);
});

test('filterCommits matches a non-ASCII subject ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'CAFÉ ☕'), [2]);
});

test('filterCommits matches a hex query of 4 characters as a hash prefix, ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'FFEE'), [1]);
});

test('filterCommits does not match a hex query of 3 characters as a hash prefix', () => {
  assert.deepEqual(filterCommits(commits, 'ffe'), []);
});

test('filterCommits does not match a hex query inside a hash', () => {
  assert.deepEqual(filterCommits(commits, '3344'), []);
});

test('filterCommits matches every commit for a blank query', () => {
  assert.deepEqual(filterCommits(commits, '  '), [0, 1, 2]);
});

test('scopeOptions lists All branches, HEAD, the local branches, then the remote branches, without tags', () => {
  const { refs } = parseRefs(recorded(loadFixtures(), 'refs'));

  assert.deepEqual(scopeOptions(refs), [
    { value: 'all', label: 'All branches', group: null },
    { value: 'head', label: 'HEAD', group: null },
    { value: 'refs/heads/b', label: 'b', group: 'Local' },
    { value: 'refs/heads/c', label: 'c', group: 'Local' },
    { value: 'refs/heads/d', label: 'd', group: 'Local' },
    { value: 'refs/heads/feature/a', label: 'feature/a', group: 'Local' },
    { value: 'refs/heads/main', label: 'main', group: 'Local' },
    { value: 'refs/heads/x', label: 'x', group: 'Local' },
    { value: 'refs/heads/y', label: 'y', group: 'Local' },
    { value: 'refs/remotes/origin/main', label: 'origin/main', group: 'Remote' },
  ]);
});

test('scopeOptions sorts each group by name ignoring case', () => {
  const ref = (name, kind) => ({ name, short: name.split('/').slice(2).join('/'), kind, hash: 'abcd', current: false });
  const refs = [
    ref('refs/remotes/origin/zeta', 'remote'),
    ref('refs/heads/main', 'branch'),
    ref('refs/remotes/origin/Alpha', 'remote'),
    ref('refs/heads/Feature', 'branch'),
    ref('refs/heads/bugfix', 'branch'),
  ];

  assert.deepEqual(
    scopeOptions(refs).map((option) => option.label),
    ['All branches', 'HEAD', 'bugfix', 'Feature', 'main', 'origin/Alpha', 'origin/zeta'],
  );
});
