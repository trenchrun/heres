import { test } from 'node:test';
import assert from 'node:assert/strict';
import { layoutGraph } from '../js/graph.js';
import { parseLog } from '../js/parse.js';
import { assertConnected, loadFixtures, recorded } from './helpers.js';

function history(...lines) {
  return lines.map((line) => {
    const [hash, ...parents] = line.split(' ');
    return { hash, parents };
  });
}

const lanes = (graph) => graph.nodes.map((node) => node.lane);
const colors = (graph) => graph.nodes.map((node) => node.color);
const sorted = (edges) => [...edges].sort((a, b) => a.from - b.from || a.to - b.to);
const edge = (from, to, color) => ({ from, to, color });

test('a linear history stays in lane 0 with one colour', () => {
  const graph = layoutGraph(history('C B', 'B A', 'A'));

  assert.deepEqual(graph, {
    nodes: [
      { lane: 0, color: 0 },
      { lane: 0, color: 0 },
      { lane: 0, color: 0 },
    ],
    edges: [[edge(0, 0, 0)], [edge(0, 0, 0)], []],
    tails: [],
    width: 1,
  });
});

test('a merge parent opens lane 1 with a new colour and rejoins lane 0 at the fork point', () => {
  const graph = layoutGraph(history('M B F', 'F A', 'B A', 'A'));

  assert.deepEqual(
    { nodes: graph.nodes, edges: graph.edges.map(sorted), width: graph.width },
    {
      nodes: [
        { lane: 0, color: 0 },
        { lane: 1, color: 1 },
        { lane: 0, color: 0 },
        { lane: 0, color: 0 },
      ],
      edges: [[edge(0, 0, 0), edge(0, 1, 1)], [edge(0, 0, 0), edge(1, 1, 1)], [edge(0, 0, 0), edge(1, 0, 1)], []],
      width: 2,
    },
  );
});

test('an octopus merge opens two extra lanes', () => {
  const graph = layoutGraph(history('O A B C', 'C A', 'B A', 'A'));

  assert.deepEqual(
    { lanes: lanes(graph), firstRow: sorted(graph.edges[0]), width: graph.width },
    { lanes: [0, 2, 1, 0], firstRow: [edge(0, 0, 0), edge(0, 1, 1), edge(0, 2, 2)], width: 3 },
  );
});

test('two tips sharing a parent converge at it', () => {
  const graph = layoutGraph(history('T1 P', 'T2 P', 'P'));

  assert.deepEqual(
    { lanes: lanes(graph), intoParent: sorted(graph.edges[1]) },
    { lanes: [0, 1, 0], intoParent: [edge(0, 0, 0), edge(1, 0, 1)] },
  );
});

test('a lane freed at a convergence is reused by the next tip, with a new colour', () => {
  const graph = layoutGraph(history('T1 A', 'T2 B', 'B A', 'A R', 'T3 R', 'R'));

  assert.deepEqual({ lanes: lanes(graph), colors: colors(graph) }, { lanes: [0, 1, 1, 0, 1, 0], colors: [0, 1, 1, 0, 2, 0] });
});

test('a parent outside the list becomes a tail', () => {
  const graph = layoutGraph(history('C X'));

  assert.deepEqual({ edges: graph.edges, tails: graph.tails }, { edges: [[]], tails: [edge(0, 0, 0)] });
});

test('a merge parent outside the list keeps its lane open to a tail', () => {
  const graph = layoutGraph(history('M A X', 'A'));

  assert.deepEqual(
    { edges: graph.edges.map(sorted), tails: graph.tails },
    { edges: [[edge(0, 0, 0), edge(0, 1, 1)], []], tails: [edge(1, 1, 1)] },
  );
});

test('the first-parent chain keeps its colour, and a merge from it takes the merged lane\'s colour', () => {
  const graph = layoutGraph(history('A3 A2', 'F2 F1 A2', 'F1 A1', 'A2 A1', 'A1'));

  assert.deepEqual(
    { lanes: lanes(graph), colors: colors(graph), mergeRow: sorted(graph.edges[1]) },
    { lanes: [0, 1, 1, 0, 0], colors: [0, 1, 1, 0, 0], mergeRow: [edge(0, 0, 0), edge(1, 0, 0), edge(1, 1, 1)] },
  );
});

test('an empty history has no lanes', () => {
  assert.deepEqual(layoutGraph([]), { nodes: [], edges: [], tails: [], width: 0 });
});

test('the criss-cross merges are connected', () => {
  const commits = history('MY Y1 X1', 'MX X1 Y1', 'X1 B', 'Y1 B', 'B');

  assertConnected(commits, layoutGraph(commits));
});

test('the scripted log is connected', () => {
  const { commits } = parseLog(recorded(loadFixtures(), 'log', { scope: 'all' }));

  assertConnected(commits, layoutGraph(commits));
});

test('a log cut off inside a branch is connected', () => {
  const { commits } = parseLog(recorded(loadFixtures(), 'log', { scope: 'refs/heads/y' }));

  assertConnected(commits.slice(0, 4), layoutGraph(commits.slice(0, 4)));
});
