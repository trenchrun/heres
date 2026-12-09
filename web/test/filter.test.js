import { test } from 'node:test';
import assert from 'node:assert/strict';
import { filterCommits, scopeOptions } from '../js/filter.js';
import { parseRefs } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const commits = [
  { hash: 'a1b2c3d4e5f60718293a4b5c6d7e8f9012345678', author: 'Ada Lovelace', email: 'ada@example.com', subject: 'Add the engine', coauthors: [] },
  {
    hash: 'ffee0011223344556677889900aabbccddeeff00',
    author: 'Grace Hopper',
    email: 'grace@navy.example',
    subject: 'Fix the compiler',
    coauthors: [{ name: 'Mary Jackson', email: 'mary@example.net' }, { name: 'Katherine Johnson', email: 'katherine@nasa.example' }],
  },
  { hash: '0123456789abcdef0123456789abcdef01234567', author: 'Alan Turing', email: 'alan@example.org', subject: 'Café ☕ for the machine', coauthors: [] },
];
const agent = { name: 'Claude', role: 'co-author', identity: 'Claude Sonnet 5 <noreply@anthropic.com>' };
const agents = [[agent], [], [agent]];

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

test('filterCommits matches a co-author\'s name ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'JOHNSON'), [1]);
});

test('filterCommits matches a co-author\'s email ignoring case', () => {
  assert.deepEqual(filterCommits(commits, 'Example.NET'), [1]);
});

test('filterCommits keeps every agent commit for a blank query with agents', () => {
  assert.deepEqual(filterCommits(commits, '', agents), [0, 2]);
});

test('filterCommits keeps only the agent commits that match the query with agents', () => {
  assert.deepEqual([filterCommits(commits, 'the', agents), filterCommits(commits, 'turing', agents), filterCommits(commits, 'hopper', agents)], [
    [0, 2],
    [2],
    [],
  ]);
});

test('filterCommits keeps commits without agents when agents is null', () => {
  assert.deepEqual(filterCommits(commits, 'the', null), [0, 1, 2]);
});

test('scopeOptions lists All branches, HEAD, the local branches, then the remote branches, without tags', () => {
  const { refs } = parseRefs(recorded(loadFixtures(), 'refs'));

  assert.deepEqual(scopeOptions(refs, git), [
    { value: 'all', label: 'All branches', group: null },
    { value: 'head', label: 'HEAD', group: null },
    { value: 'refs/heads/abandoned', label: 'abandoned', group: 'Local' },
    { value: 'refs/heads/b', label: 'b', group: 'Local' },
    { value: 'refs/heads/c', label: 'c', group: 'Local' },
    { value: 'refs/heads/d', label: 'd', group: 'Local' },
    { value: 'refs/heads/feature/a', label: 'feature/a', group: 'Local' },
    { value: 'refs/heads/main', label: 'main', group: 'Local' },
    { value: 'refs/heads/squashed', label: 'squashed', group: 'Local' },
    { value: 'refs/heads/x', label: 'x', group: 'Local' },
    { value: 'refs/heads/y', label: 'y', group: 'Local' },
    { value: 'refs/heads/z', label: 'z', group: 'Local' },
    { value: 'refs/remotes/origin/b', label: 'origin/b', group: 'Remote' },
    { value: 'refs/remotes/origin/main', label: 'origin/main', group: 'Remote' },
    { value: 'refs/remotes/origin/remote-only', label: 'origin/remote-only', group: 'Remote' },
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
    scopeOptions(refs, git).map((option) => option.label),
    ['All branches', 'HEAD', 'bugfix', 'Feature', 'main', 'origin/Alpha', 'origin/zeta'],
  );
});

test('scopeOptions names the scopes and groups in plain words', () => {
  const ref = (name, kind) => ({ name, short: name.split('/').slice(2).join('/'), kind, hash: 'abcd', current: false });
  const refs = [ref('refs/heads/main', 'branch'), ref('refs/remotes/origin/main', 'remote')];

  assert.deepEqual(scopeOptions(refs, WORDS.plainWords), [
    { value: 'all', label: 'All drafts', group: null },
    { value: 'head', label: "The folder's version", group: null },
    { value: 'refs/heads/main', label: 'main', group: 'Drafts' },
    { value: 'refs/remotes/origin/main', label: 'origin/main', group: 'Online copy' },
  ]);
});
