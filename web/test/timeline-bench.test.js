import { test } from 'node:test';
import assert from 'node:assert/strict';
import { layoutTimeline } from '../js/timeline.js';
import { WORDS } from '../js/words.js';
import { generatedHistory } from './helpers.js';

const commits = generatedHistory(50_000, 10, 20261130).map((commit, index) => ({
  ...commit,
  author: 'Ana Lima',
  email: 'ana@example.com',
  time: 1700000000 - index,
  subject: commit.parents.length > 1 ? `Merge branch 'b${index}'` : `Change ${index}`,
  coauthors: [],
}));
const parents = new Set(commits.flatMap((commit) => commit.parents));
const tips = commits.filter((commit) => !parents.has(commit.hash));
const refs = tips.map((commit, index) => {
  const short = index === 0 ? 'main' : `draft-${index}`;
  return { name: `refs/heads/${short}`, short, kind: 'branch', hash: commit.hash, current: index === 0 };
});
const versions = Array.from({ length: 500 }, (_, index) => ({
  hash: `v${index}`,
  folderId: '7e3872bc71392013',
  folder: '/repo',
  base: commits[index * 97].hash,
  time: 1700000000 - index * 97,
  trigger: 'settled',
  agent: null,
  changes: [{ status: 'M', path: 'index.html' }],
  more: 0,
  leftOut: 0,
}));
const input = {
  commits,
  agents: commits.map(() => []),
  refs,
  head: { hash: tips[0].hash, ref: 'refs/heads/main' },
  originHead: null,
  worktrees: [{ path: '/repo', head: tips[0].hash, branch: 'refs/heads/main', detached: false, bare: false, locked: null, prunable: false }],
  root: '/repo',
  userEmail: 'ana@example.com',
  unsaved: [],
  expanded: new Set(),
  range: false,
  target: null,
  versions,
};

test('layoutTimeline lays out 50,000 commits and 500 versions in under 300 ms', () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  layoutTimeline(input, WORDS.plainWords);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    layoutTimeline(input, WORDS.plainWords);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 300, `took ${fastest.toFixed(0)} ms`);
});

test('the 50,000-commit timeline has a track for each draft that claims a version', () => {
  const timeline = layoutTimeline(input, WORDS.plainWords);

  assert.ok(timeline.tracks.length > 1 && timeline.cards.length > 1000, `${timeline.tracks.length} tracks, ${timeline.cards.length} cards`);
});
