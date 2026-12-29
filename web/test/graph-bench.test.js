import { test } from 'node:test';
import assert from 'node:assert/strict';
import { layoutGraph } from '../js/graph.js';
import { assertConnected, generatedHistory } from './helpers.js';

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
