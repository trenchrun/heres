import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';
import { parseChanges, parseLog, parseUncommitted } from '../js/parse.js';

const fixturesFolder = new URL('./fixtures/', import.meta.url);

export function loadFixtures(name = 'scripted') {
  return JSON.parse(readFileSync(new URL(`${name}.json`, fixturesFolder), 'utf8'));
}

export function recorded(fixtures, kind, params = {}) {
  const request = fixtures.requests.find((entry) => entry.kind === kind && isDeepStrictEqual(entry.params, params));
  if (!request) throw new Error(`${fixtures.name} has no recorded ${kind} request with params ${JSON.stringify(params)}`);
  if (!request.reply.ok) throw new Error(`${fixtures.name}'s recorded ${kind} request failed: ${request.reply.error.message}`);
  return request.reply.data;
}

export function recordedDiff(fixtures, subject, path) {
  const { commits } = parseLog(recorded(fixtures, 'log', { scope: 'all' }));
  const commit = commits.find((candidate) => candidate.subject === subject);
  const parent = commit.parents[0] ?? 'empty';
  const change = parseChanges(recorded(fixtures, 'changes', { hash: commit.hash, parent })).find((entry) => entry.path === path);
  const params = { hash: commit.hash, parent, path };
  if (change.oldPath !== null) params.oldPath = change.oldPath;
  const ids = [change.oldBlob, change.newBlob].filter((id) => !/^0+$/.test(id));
  return { change, diff: recorded(fixtures, 'fileDiff', params).diff, blobs: recorded(fixtures, 'blobs', { ids }) };
}

export function recordedUncommitted(fixtures, path, base) {
  const { head, changes } = parseUncommitted(recorded(fixtures, 'uncommitted', base === undefined ? {} : { base }));
  const change = changes.find((entry) => entry.path === path);
  if (change.untracked) return { change, ...recorded(fixtures, 'untrackedDiff', { path }), blobs: { check: '', small: '' } };
  const params = { parent: base ?? head ?? 'empty', path };
  if (change.oldPath !== null) params.oldPath = change.oldPath;
  const ids = [change.oldBlob].filter((id) => !/^0+$/.test(id));
  const blobs = ids.length > 0 ? recorded(fixtures, 'blobs', { ids }) : { check: '', small: '' };
  return { change, ...recorded(fixtures, 'uncommittedDiff', params), blobs };
}

export function assertConnected(commits, { nodes, edges, tails }) {
  const last = commits.length - 1;
  const outgoing = (row) => (row === last ? [...edges[row], ...tails] : edges[row]);
  for (let row = 0; row <= last; row++) {
    const arriving = new Set(row > 0 ? edges[row - 1].map((edge) => edge.to) : []);
    const leaving = new Set(outgoing(row).map((edge) => edge.from));
    for (const edge of outgoing(row)) {
      assert.ok(edge.from === nodes[row].lane || arriving.has(edge.from), `a line starts in mid-air at row ${row}, lane ${edge.from}`);
    }
    for (const lane of arriving) {
      assert.ok(lane === nodes[row].lane || leaving.has(lane), `a line stops in mid-air at row ${row}, lane ${lane}`);
    }
  }

  const rows = new Map(commits.map((commit, row) => [commit.hash, row]));
  commits.forEach((commit, row) => {
    for (const parent of commit.parents) {
      const target = rows.get(parent);
      if (target === undefined) continue;
      let reached = new Set([nodes[row].lane]);
      for (let at = row; at < target; at++) {
        reached = new Set(edges[at].filter((edge) => reached.has(edge.from)).map((edge) => edge.to));
        if (at + 1 < target) reached.delete(nodes[at + 1].lane);
      }
      assert.ok(reached.has(nodes[target].lane), `no line from ${commit.hash} at row ${row} to its parent ${parent} at row ${target}`);
    }
  });
}
