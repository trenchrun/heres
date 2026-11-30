import { readFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';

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
