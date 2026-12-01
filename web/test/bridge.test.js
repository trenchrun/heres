import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { createBridge, latest } from '../js/bridge.js';
import { loadFixtures, recorded } from './helpers.js';

const page = new URL('../index.html', import.meta.url);
const scripted = loadFixtures();

async function readWebFile(url) {
  try {
    const text = await readFile(fileURLToPath(url), 'utf8');
    return { ok: true, status: 200, json: async () => JSON.parse(text) };
  } catch {
    return { ok: false, status: 404, json: async () => assert.fail(`${url} is missing`) };
  }
}

function servedFiles(files) {
  return async (url) => {
    const path = new URL(url).pathname.split('/web/')[1];
    return path in files ? { ok: true, status: 200, json: async () => files[path] } : { ok: false, status: 404 };
  };
}

function mockBridge(search = '?mock', fetch = readWebFile) {
  return createBridge(new URL(search, page), { fetch, actionDelay: 0 });
}

function deferred() {
  let resolve;
  const promise = new Promise((done) => (resolve = done));
  return { promise, resolve };
}

const settled = () => new Promise((done) => setImmediate(done));

test('the mock bridge replays a recorded log reply', async () => {
  const data = await mockBridge().request('log', { scope: 'all' });

  assert.deepEqual(data, recorded(scripted, 'log', { scope: 'all' }));
});

test('mock lookups match params whatever their key order', async () => {
  const [hash, parent] = recorded(scripted, 'log', { scope: 'all' }).log.split('\0');

  const data = await mockBridge().request('changes', { parent, hash });

  assert.deepEqual(data, recorded(scripted, 'changes', { hash, parent }));
});

test('an unrecorded request rejects with notRecorded, naming its kind and params', async () => {
  await assert.rejects(mockBridge().request('commit', { hash: 'abcd' }), (error) => {
    assert.equal(error.code, 'notRecorded');
    assert.match(error.message, /commit \{"hash":"abcd"\}/);
    return true;
  });
});

test('a recorded error reply rejects with its code', async () => {
  const fixtures = {
    version: 1,
    name: 'errors',
    requests: [
      { kind: 'log', params: { scope: 'refs/heads/gone' }, reply: { ok: false, error: { code: 'gitFailed', message: 'fatal: bad revision' } } },
    ],
  };
  const bridge = mockBridge('?mock=errors', servedFiles({ 'test/fixtures/errors.json': fixtures }));

  await assert.rejects(bridge.request('log', { scope: 'refs/heads/gone' }), { code: 'gitFailed', message: 'fatal: bad revision' });
});

test('a set missing from test/fixtures is loaded from dev-fixtures', async () => {
  const fixtures = { version: 1, name: 'local', requests: [{ kind: 'refs', params: {}, reply: { ok: true, data: { forEachRef: '', head: '' } } }] };
  const bridge = mockBridge('?mock=local', servedFiles({ 'dev-fixtures/local.json': fixtures }));

  assert.deepEqual(await bridge.request('refs', {}), { forEachRef: '', head: '' });
});

test('mock setPrefs merges top-level keys into the prefs it returns', async () => {
  const bridge = mockBridge();

  await bridge.request('setPrefs', { global: { diffLayout: 'split' } });
  await bridge.request('setPrefs', { global: { other: 1 }, repo: { scope: 'all' } });

  assert.deepEqual(await bridge.request('prefs', {}), { global: { diffLayout: 'split', other: 1 }, repo: { scope: 'all' } });
});

test('mock takeNavigation returns the URL\'s commit and file once, then nothing', async () => {
  const bridge = mockBridge('?mock&navigate=ab478e0dbc949ea98285b5102daa4c107dc22dd6&file=src/util.txt');

  const replies = [await bridge.request('takeNavigation'), await bridge.request('takeNavigation')];

  assert.deepEqual(replies, [{ commit: 'ab478e0dbc949ea98285b5102daa4c107dc22dd6', file: 'src/util.txt' }, {}]);
});

test('mock takeNavigation returns a commit without a file when the URL names none', async () => {
  const bridge = mockBridge('?mock&navigate=ab478e0dbc949ea98285b5102daa4c107dc22dd6');

  assert.deepEqual(await bridge.request('takeNavigation'), { commit: 'ab478e0dbc949ea98285b5102daa4c107dc22dd6' });
});

test('mock takeNavigation returns nothing without a navigate parameter', async () => {
  assert.deepEqual(await mockBridge().request('takeNavigation'), {});
});

test('mock setSelection replies with nothing and keeps the last report as gitview.lastSelection', async () => {
  const bridge = mockBridge();
  const report = {
    commit: 'ab478e0dbc949ea98285b5102daa4c107dc22dd6',
    parent: 'empty',
    file: { path: 'src/util.txt', oldPath: null },
    lines: [{ kind: '+', old: null, new: 1, text: 'util' }],
    truncated: false,
  };

  const reply = await bridge.request('setSelection', { commit: null, parent: null, file: null, lines: [], truncated: false });
  await bridge.request('setSelection', report);

  assert.deepEqual({ reply, last: globalThis.gitview.lastSelection }, { reply: {}, last: report });
});

test('mock fetch and pull succeed with nothing', async () => {
  const bridge = mockBridge();

  assert.deepEqual([await bridge.request('fetch'), await bridge.request('pull')], [{}, {}]);
});

test('mock actionError=pull fails pull with git\'s multi-line message and leaves fetch succeeding', async () => {
  const bridge = mockBridge('?mock&actionError=pull');

  await assert.rejects(bridge.request('pull'), (error) => {
    assert.equal(error.code, 'gitFailed');
    assert.match(error.message, /^error: Your local changes to the following files would be overwritten by merge:\n\t\S+\n/);
    return true;
  });
  assert.deepEqual(await bridge.request('fetch'), {});
});

test('mock aheadBehind=0,3 replaces the recorded counts', async () => {
  const data = await mockBridge('?mock&aheadBehind=0,3').request('aheadBehind', { upstream: 'refs/remotes/origin/main' });

  assert.deepEqual(data, { counts: '0\t3\n' });
});

test('the WebKit bridge posts the kind and params and resolves with the reply data', async () => {
  const posted = [];
  const postMessage = async (message) => {
    posted.push(message);
    return { ok: true, data: { name: 'repo' } };
  };
  globalThis.webkit = { messageHandlers: { gitview: { postMessage } } };
  try {
    const data = await createBridge(new URL(page)).request('repoInfo', {});

    assert.deepEqual({ posted, data }, { posted: [{ kind: 'repoInfo', params: {} }], data: { name: 'repo' } });
  } finally {
    delete globalThis.webkit;
  }
});

test('events from Swift reach the listeners', () => {
  const events = [];
  mockBridge().onEvent((event) => events.push(event));

  globalThis.gitview.onEvent({ type: 'command', name: 'focusSearch' });

  assert.deepEqual(events, [{ type: 'command', name: 'focusSearch' }]);
});

test('latest() delivers only the newest of two overlapping calls', async () => {
  const replies = [deferred(), deferred()];
  const load = latest((index) => replies[index].promise);
  const outcomes = [];

  load(0).then((value) => outcomes.push(value), (error) => outcomes.push(error));
  load(1).then((value) => outcomes.push(value), (error) => outcomes.push(error));
  replies[0].resolve('first');
  await settled();
  replies[1].resolve('second');
  await settled();

  assert.deepEqual(outcomes, ['second']);
});

test('latest() settles a call that nothing superseded', async () => {
  const load = latest(async (value) => value);

  assert.equal(await load('only'), 'only');
});
