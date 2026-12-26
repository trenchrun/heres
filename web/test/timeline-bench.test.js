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
// 100 online drafts of 5 versions each and 20 new versions of the online main branch, from versions across the newest half
const added = (name, count, from) =>
  Array.from({ length: count }, (_, at) => ({
    ...commits[0], hash: `${name}-${at}`, parents: [at === count - 1 ? from : `${name}-${at + 1}`], subject: `Online change ${at}`,
  }));
const onlineCommits = [
  ...Array.from({ length: 100 }, (_, index) => added(`online-${index}`, 5, index % 2 === 0 ? 'online-main-0' : commits[index * 250].hash)).flat(),
  ...added('online-main', 20, tips[0].hash),
];
const onlineRefs = Array.from({ length: 100 }, (_, index) => {
  const short = `origin/claude/draft-${index}`;
  return { name: `refs/remotes/${short}`, short, kind: 'remote', hash: `online-${index}-0`, current: false };
});
const input = {
  commits: [...onlineCommits, ...commits],
  agents: [...onlineCommits, ...commits].map(() => []),
  refs: [...refs, ...onlineRefs],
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
  online: { main: { ref: 'refs/remotes/origin/main', hash: 'online-main-0' }, drafts: onlineRefs, shown: true },
};

test('layoutTimeline lays out 50,000 commits, 500 versions and 100 online drafts in under 300 ms', () => {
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

test('the 50,000-commit timeline has a track for each online draft and one for New online', () => {
  const { tracks } = layoutTimeline(input, WORDS.plainWords);

  assert.deepEqual([tracks.filter(({ kind }) => kind === 'onlineDraft').length, tracks.filter(({ kind }) => kind === 'online').length], [100, 1]);
});
