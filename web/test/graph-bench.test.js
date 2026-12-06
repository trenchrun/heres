import { test } from 'node:test';
import assert from 'node:assert/strict';
import { layoutGraph } from '../js/graph.js';
import { assertConnected } from './helpers.js';

function seededRandom(seed) {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function generatedHistory(count, branchCount, seed) {
  const random = seededRandom(seed);
  const pick = (except) => (except + 1 + Math.floor(random() * (branchCount - 1))) % branchCount;
  const hashOf = (index) => index.toString(16).padStart(40, '0');
  const created = [{ hash: hashOf(0), parents: [] }];
  const tips = new Array(branchCount).fill(created[0].hash);
  while (created.length < count) {
    const branch = Math.floor(random() * branchCount);
    const roll = random();
    const hash = hashOf(created.length);
    if (roll < 0.06) {
      const other = pick(branch);
      created.push({ hash, parents: tips[branch] === tips[other] ? [tips[branch]] : [tips[branch], tips[other]] });
      tips[branch] = hash;
    } else if (roll < 0.08) {
      const target = pick(branch);
      created.push({ hash, parents: tips[target] === tips[branch] ? [tips[target]] : [tips[target], tips[branch]] });
      tips[target] = hash;
      tips[branch] = hash;
    } else {
      created.push({ hash, parents: [tips[branch]] });
      tips[branch] = hash;
    }
  }
  return created.reverse();
}

const commits = generatedHistory(50_000, 10, 20261130);

test('layoutGraph lays out 50,000 commits in under 300 ms', () => {
  // the first run warms up the JIT; the fastest of three timed runs discounts the test files running beside this one
  layoutGraph(commits);
  let fastest = Infinity;
  for (let run = 0; run < 3; run++) {
    const start = performance.now();
    layoutGraph(commits);
    fastest = Math.min(fastest, performance.now() - start);
  }

  assert.ok(fastest < 300, `took ${fastest.toFixed(0)} ms`);
});

test('the 50,000-commit layout is connected', () => {
  assertConnected(commits, layoutGraph(commits));
});
