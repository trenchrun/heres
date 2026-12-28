import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { createBridge, latest } from '../js/bridge.js';
import { parseLog } from '../js/parse.js';
import { newReplies, parseCommitReplies } from '../js/reply-lines.js';
import { parsePictures } from '../js/site-pictures.js';
import { parseServers } from '../js/site-source.js';
import { parseClaudeStatus, parseSetupReply } from '../js/setup-model.js';
import { loadFixtures, recorded, recordedDiff } from './helpers.js';

const page = new URL('../index.html', import.meta.url);
const settingsPage = new URL('../settings.html', import.meta.url);
const setupPage = new URL('../setup.html', import.meta.url);
const scripted = loadFixtures();
const edited = loadFixtures('scripted-edited');
const defaultSettings = recorded(loadFixtures('settings'), 'settings');
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const website = loadFixtures('website');
const siteCommits = parseLog(recorded(website, 'log', website.requests.find((request) => request.kind === 'log').params)).commits;
const heroText = siteCommits.find((commit) => commit.subject === 'Change the hero text');
const sentReview = {
  review: {
    id: 'A1B2C3D4-0000-4000-8000-000000000001',
    comments: [1, 2, 3].map((number) => ({ number, uncommitted: true, file: 'src/app/main.txt', text: `Comment ${number}.` })),
  },
  sent: [2, 3],
  drafts: 0,
};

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
  return createBridge(new URL(search, page), { fetch, actionDelay: 0, agentDelay: 0 });
}

function nextEvent(bridge, type) {
  return new Promise((resolve) => {
    const stop = bridge.onEvent((event) => {
      if (event.type !== type) return;
      stop();
      resolve(event);
    });
  });
}

function deferred() {
  let resolve;
  const promise = new Promise((done) => (resolve = done));
  return { promise, resolve };
}

const settled = () => new Promise((done) => setImmediate(done));

function settingsBridge(search = '?mock') {
  return createBridge(new URL(search, settingsPage), { fetch: readWebFile, connectDelay: 0 });
}

function setupBridge(search = '?mock') {
  return createBridge(new URL(search, setupPage), { fetch: readWebFile, connectDelay: 0 });
}

function withSettings(settings) {
  return { ...defaultSettings, settings: { ...defaultSettings.settings, ...settings } };
}

async function withStorage(body) {
  const items = new Map();
  globalThis.localStorage = {
    getItem: (key) => items.get(key) ?? null,
    setItem: (key, value) => items.set(key, String(value)),
    removeItem: (key) => items.delete(key),
  };
  try {
    await body();
  } finally {
    delete globalThis.localStorage;
  }
}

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

const office = loadFixtures('office');
const officeHash = (subject) => parseLog(recorded(office, 'log', { scope: 'all' })).commits.find((commit) => commit.subject === subject).hash;
const brochure = 'marketing/brochure.pdf';

test('mock pdfPage replays the page\'s drawing recorded at 600 pixels, whatever width it asks', async () => {
  const hash = officeHash('Add the claim form and old files');

  const data = await mockBridge('?mock=office').request('pdfPage', { hash, path: brochure, page: 7, width: 1400 });

  assert.deepEqual(data, recorded(office, 'pdfPage', { hash, path: brochure, page: 7, width: 600 }));
});

test('mock pdfPage replays the drawing recorded for a page with the same fingerprint in another version', async () => {
  const drawn = officeHash('Add the claim form and old files');

  const data = await mockBridge('?mock=office').request('pdfPage', { hash: officeHash('Start the office files'), path: brochure, page: 2, width: 800 });

  assert.deepEqual(data, recorded(office, 'pdfPage', { hash: drawn, path: brochure, page: 3, width: 600 }));
});

test('mock pdfPage past a recorded PDF\'s last page rejects with notRecorded', async () => {
  const request = mockBridge('?mock=office').request('pdfPage', { hash: officeHash('Start the office files'), path: brochure, page: 7, width: 600 });

  await assert.rejects(request, { code: 'notRecorded' });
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

  assert.deepEqual(await bridge.request('prefs', {}), { global: { diffLayout: 'split', other: 1 }, window: {}, repo: { scope: 'all' } });
});

test('mock setPrefs merges window\'s top-level keys, which prefs returns', async () => {
  const bridge = mockBridge();

  await bridge.request('setPrefs', { window: { splits: { log: 0.5, top: 0.5 }, other: 1 } });
  await bridge.request('setPrefs', { window: { splits: { log: 0.4, top: 0.6 } } });

  assert.deepEqual((await bridge.request('prefs', {})).window, { splits: { log: 0.4, top: 0.6 }, other: 1 });
});

test('mock showWorktree replies with nothing', async () => {
  assert.deepEqual(await mockBridge().request('showWorktree', { path: '/fixtures/y' }), {});
});

test('mock worktreeError fails showWorktree as a path that isn\'t a worktree of the repository', async () => {
  await assert.rejects(mockBridge('?mock&worktreeError').request('showWorktree', { path: '/fixtures/y' }), {
    code: 'invalidRequest',
    message: "Invalid path: isn't a worktree of this repository.",
  });
});

test('mock worktreesError fails worktrees as git does', async () => {
  await assert.rejects(mockBridge('?mock&worktreesError').request('worktrees', { full: true }), {
    code: 'gitFailed',
    message: 'fatal: bad config line 12 in file /fixtures/scripted/.git/config',
  });
});

test('mock showWorktree keeps its params as heres.lastShownWorktree', async () => {
  await mockBridge().request('showWorktree', { path: '/fixtures/y', open: 'work' });

  assert.deepEqual(globalThis.heres.lastShownWorktree, { path: '/fixtures/y', open: 'work' });
});

const menu = {
  items: [{ id: 'copy-path', title: 'Copy Path', enabled: true }, { separator: true }, { id: 'switch', title: 'Switch to Worktree', enabled: false }],
  x: 120,
  y: 48,
};

test('mock contextMenu keeps the menu as heres.lastMenu and chooses nothing without menu', async () => {
  const reply = await mockBridge().request('contextMenu', menu);

  assert.deepEqual({ reply, last: globalThis.heres.lastMenu }, { reply: { chosen: null }, last: menu });
});

test('mock menu=<id> chooses that item when the menu holds it enabled, and nothing otherwise', async () => {
  const chosen = async (id) => (await mockBridge(`?mock&menu=${id}`).request('contextMenu', menu)).chosen;

  assert.deepEqual([await chosen('copy-path'), await chosen('switch'), await chosen('reveal')], ['copy-path', null, null]);
});

test('mock link replies with the commit\'s heres://open URL in the set\'s recorded folder', async () => {
  const reply = await mockBridge().request('link', { commit: commits[0].hash });

  assert.deepEqual(reply, { url: `heres://open?repo=/fixtures/scripted&commit=${commits[0].hash}` });
});

test('mock link with a base, a file and lines replies with them in OpenTarget\'s order', async () => {
  const [head, base] = commits;
  const reply = await mockBridge().request('link', { commit: head.hash, base: base.hash, file: 'src/app.js', lines: { side: 'old', start: 3, end: 5 } });

  assert.deepEqual(reply, { url: `heres://open?repo=/fixtures/scripted&commit=${head.hash}&base=${base.hash}&file=src/app.js&lines=3-5&side=old` });
});

test('mock link to a single line names it once', async () => {
  const reply = await mockBridge().request('link', { commit: commits[0].hash, file: 'a.txt', lines: { side: 'new', start: 4, end: 4 } });

  assert.deepEqual(reply, { url: `heres://open?repo=/fixtures/scripted&commit=${commits[0].hash}&file=a.txt&lines=4&side=new` });
});

const copyMenu = { items: [{ id: 'send', title: 'Send File to Agent', shortcut: 'sendSelection' }, { separator: true }, { copy: true }], x: 4, y: 8 };

test('mock contextMenu keeps a menu holding a Copy item as heres.lastMenu, and menu=<id> never chooses the Copy item', async () => {
  const chosen = async (search) => (await mockBridge(search).request('contextMenu', copyMenu)).chosen;

  assert.deepEqual(
    { choices: [await chosen('?mock'), await chosen('?mock&menu=copy'), await chosen('?mock&menu=')], last: globalThis.heres.lastMenu },
    { choices: [null, null, null], last: copyMenu },
  );
});

test('mock revealInFinder replies with nothing and keeps the path as heres.lastRevealed', async () => {
  const reply = await mockBridge().request('revealInFinder', { path: '/fixtures/y' });

  assert.deepEqual({ reply, last: globalThis.heres.lastRevealed }, { reply: {}, last: '/fixtures/y' });
});

test('mock openQuickLook replies with nothing and keeps the sides as heres.lastQuickLook', async () => {
  const sides = { old: { hash: commits[1].hash, path: 'art/badge.psd' }, new: { hash: null, path: 'art/badge.psd' } };
  const reply = await mockBridge().request('openQuickLook', sides);

  assert.deepEqual({ reply, last: globalThis.heres.lastQuickLook }, { reply: {}, last: sides });
});

test('mock copyText replies with nothing and keeps the text as heres.lastCopied', async () => {
  const reply = await mockBridge().request('copyText', { text: '/fixtures/y' });

  assert.deepEqual({ reply, last: globalThis.heres.lastCopied }, { reply: {}, last: '/fixtures/y' });
});

test('mock screenshot replies with numbered paths and discardScreenshots with nothing, both kept as heres.screenshots', async () => {
  const bridge = mockBridge();
  const rect = { x: 0, y: 0, width: 10, height: 10 };

  const replies = [
    await bridge.request('screenshot', { view: 'page', rect }),
    await bridge.request('screenshot', { view: 'after', rect }),
    await bridge.request('discardScreenshots', { paths: ['/mock/screenshots/1.png'] }),
  ];

  assert.deepEqual({ replies, screenshots: globalThis.heres.screenshots }, {
    replies: [{ path: '/mock/screenshots/1.png' }, { path: '/mock/screenshots/2.png' }, {}],
    screenshots: { taken: ['/mock/screenshots/1.png', '/mock/screenshots/2.png'], discarded: ['/mock/screenshots/1.png'] },
  });
});

test('mock copyScreenshots copies the screenshots it took, in order, replying with their count and keeping them as heres.lastCopiedScreenshots', async () => {
  const bridge = mockBridge();
  const rect = { x: 0, y: 0, width: 10, height: 10 };
  await bridge.request('screenshot', { view: 'page', rect });
  await bridge.request('screenshot', { view: 'page', rect });

  const reply = await bridge.request('copyScreenshots', { paths: ['/mock/screenshots/2.png', '/elsewhere/a.png', '/mock/screenshots/1.png'] });

  assert.deepEqual({ reply, copied: globalThis.heres.lastCopiedScreenshots }, {
    reply: { count: 2 },
    copied: ['/mock/screenshots/2.png', '/mock/screenshots/1.png'],
  });
});

test('mock copyScreenshots refuses with screenshotsGone when it took none of them', async () => {
  await assert.rejects(mockBridge().request('copyScreenshots', { paths: ['/elsewhere/a.png'] }), {
    code: 'screenshotsGone',
    message: 'The screenshots are gone: Heres deletes them when their review or window closes.',
  });
  assert.equal(globalThis.heres.lastCopiedScreenshots, undefined);
});

test('mock screenshotError fails screenshot with screenshotFailed and takes none', async () => {
  await assert.rejects(mockBridge('?mock&screenshotError').request('screenshot', { view: 'page', rect: { x: 0, y: 0, width: 10, height: 10 } }), {
    code: 'screenshotFailed',
    message: 'The snapshot failed.',
  });
  assert.deepEqual(globalThis.heres.screenshots, { taken: [], discarded: [] });
});

test('mock importPicture and choosePicture reply with the recorded phone screen under numbered paths, taken as screenshots are', async () => {
  const bridge = mockBridge();

  const imported = await bridge.request('importPicture', { content: 'aGVyZXM=' });
  const chosen = await bridge.request('choosePicture');
  await bridge.request('discardScreenshots', { paths: ['/mock/screenshots/picture-1.png'] });
  await bridge.request('copyScreenshots', { paths: ['/mock/screenshots/picture-2.png'] });

  const { content, ...rest } = imported;
  assert.deepEqual(rest, { path: '/mock/screenshots/picture-1.png', width: 390, height: 844 });
  assert.deepEqual(chosen, { ...imported, path: '/mock/screenshots/picture-2.png' });
  // a PNG's header holds its size after the signature and the chunk's length and type
  const png = Buffer.from(content, 'base64');
  assert.deepEqual([png.toString('latin1', 1, 4), png.readUInt32BE(16), png.readUInt32BE(20)], ['PNG', 390, 844]);
  assert.deepEqual(globalThis.heres.screenshots, {
    taken: ['/mock/screenshots/picture-1.png', '/mock/screenshots/picture-2.png'],
    discarded: ['/mock/screenshots/picture-1.png'],
  });
  assert.deepEqual(globalThis.heres.lastCopiedScreenshots, ['/mock/screenshots/picture-2.png']);
});

test('mock markPicture replies with a numbered copy of a picture it gave, taken as screenshots are', async () => {
  const bridge = mockBridge();
  const rect = { x: 10, y: 20, width: 30, height: 40 };
  const { path } = await bridge.request('choosePicture');

  const replies = [await bridge.request('markPicture', { path, rect }), await bridge.request('markPicture', { path, rect })];

  const marked = ['/mock/screenshots/marked-1.png', '/mock/screenshots/marked-2.png'];
  assert.deepEqual(replies, marked.map((copy) => ({ path: copy })));
  assert.deepEqual(globalThis.heres.screenshots.taken, [path, ...marked]);
});

test('mock markPicture refuses a path that is not a picture it gave with pictureGone', async () => {
  const bridge = mockBridge();
  const rect = { x: 0, y: 0, width: 10, height: 10 };
  const screenshot = await bridge.request('screenshot', { view: 'page', rect });

  for (const path of [screenshot.path, '/elsewhere/a.png']) {
    await assert.rejects(bridge.request('markPicture', { path, rect }), {
      code: 'pictureGone',
      message: 'The picture is gone: Heres deletes pictures when their review or window closes.',
    });
  }
});

test('mock pictureError fails importPicture and choosePicture with pictureUnreadable and takes none', async () => {
  const bridge = mockBridge('?mock&pictureError');

  for (const [kind, params] of [['importPicture', { content: 'aGVyZXM=' }], ['choosePicture', {}]]) {
    await assert.rejects(bridge.request(kind, params), { code: 'pictureUnreadable', message: "This file isn't a picture Heres can read." });
  }
  assert.deepEqual(globalThis.heres.screenshots, { taken: [], discarded: [] });
});

test('mock importPicture fails naming picture.json when it is missing or malformed', async () => {
  const picture = { version: 1, width: 390, height: 844, content: 'aGVyZXM=' };
  const message = 'test/fixtures/picture.json: expected version 1 with a width, a height and a PNG in base64.';
  const malformed = [{ ...picture, version: 2 }, { ...picture, width: '390' }, { ...picture, height: 0 }, { ...picture, content: null }];

  await assert.rejects(mockBridge('?mock', servedFiles({})).request('importPicture', { content: 'aGVyZXM=' }), {
    code: 'invalidFixtures',
    message: 'No mock picture: looked for test/fixtures/picture.json.',
  });
  for (const file of malformed) {
    const bridge = mockBridge('?mock', servedFiles({ 'test/fixtures/picture.json': file }));
    await assert.rejects(bridge.request('importPicture', { content: 'aGVyZXM=' }), { code: 'invalidFixtures', message });
  }
});

test('mock takeAutoFetch says not to fetch without ?autoFetch', async () => {
  const bridge = mockBridge('?mock');

  assert.deepEqual(await bridge.request('takeAutoFetch'), { fetch: false });
});

test('mock takeAutoFetch says to fetch once with ?autoFetch', async () => {
  const bridge = mockBridge('?mock&autoFetch');

  const replies = [await bridge.request('takeAutoFetch'), await bridge.request('takeAutoFetch')];

  assert.deepEqual(replies, [{ fetch: true }, { fetch: false }]);
});

const modes = loadFixtures('modes');

test('mock mode answers the modes fixture\'s Engineering reply without mode', async () => {
  assert.deepEqual(await mockBridge().request('mode'), recorded(modes, 'mode', { mode: 'engineering' }));
});

test('mock mode answers the fixture\'s reply for mode=engineering and mode=product', async () => {
  const replies = await Promise.all(['engineering', 'product'].map((mode) => mockBridge(`?mock&mode=${mode}`).request('mode')));

  assert.deepEqual(replies, [recorded(modes, 'mode', { mode: 'engineering' }), recorded(modes, 'mode', { mode: 'product' })]);
});

test('mock off removes the switches it names from the mode\'s reply', async () => {
  const reply = await mockBridge('?mock&mode=product&off=notes,plainStatus').request('mode');

  assert.deepEqual(reply, {
    ...recorded(modes, 'mode', { mode: 'product' }),
    on: [
      'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'onlineDrafts', 'pdfView', 'plainReplies',
      'quickLook', 'readingView', 'renderedMarkdown', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText', 'sitePictures', 'sitePreview',
      'slidesView', 'spreadsheetView', 'startPreview', 'svgCompare', 'tableView', 'taskCommits', 'translationsView', 'unsaved', 'versionNotes', 'wordView',
    ],
  });
});

test('mock mode fails with invalidRequest for a mode other than engineering or product', async () => {
  await assert.rejects(mockBridge('?mock&mode=design').request('mode'), {
    code: 'invalidRequest',
    message: 'Invalid mode: expected engineering or product.',
  });
});

test('mock off fails with invalidRequest naming a switch the mode doesn\'t have on', async () => {
  await assert.rejects(mockBridge('?mock&mode=product&off=notes,ranges').request('mode'), {
    code: 'invalidRequest',
    message: 'Invalid off: "ranges" isn\'t a switch that\'s on in product mode.',
  });
});

test('mock on turns on the switches it names in the mode\'s reply', async () => {
  const reply = await mockBridge('?mock&mode=product&on=worktrees,status').request('mode');

  assert.deepEqual(reply.on.toSorted(), [
    'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'notes', 'onlineDrafts', 'pdfView',
    'plainReplies', 'plainStatus', 'quickLook', 'readingView', 'renderedMarkdown', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText',
    'sitePictures', 'sitePreview', 'slidesView', 'spreadsheetView', 'startPreview', 'status', 'svgCompare', 'tableView', 'taskCommits', 'translationsView',
    'unsaved', 'versionNotes', 'wordView', 'worktrees',
  ]);
});

test('mock on chooses the choice tools it names in their regions', async () => {
  const reply = await mockBridge('?mock&on=timeline,timelineCard,unsaved').request('mode');

  assert.deepEqual([reply.choices, reply.on.includes('unsaved')], [
    { words: 'gitTerms', history: 'timeline', details: 'timelineCard', changes: 'lineDiff' },
    true,
  ]);
});

test('mock on applies after off', async () => {
  const reply = await mockBridge('?mock&mode=product&off=notes,plainStatus&on=notes').request('mode');

  assert.deepEqual(reply.on.toSorted(), [
    'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'notes', 'onlineDrafts', 'pdfView',
    'plainReplies', 'quickLook', 'readingView', 'renderedMarkdown', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText', 'sitePictures',
    'sitePreview', 'slidesView', 'spreadsheetView', 'startPreview', 'svgCompare', 'tableView', 'taskCommits', 'translationsView', 'unsaved', 'versionNotes',
    'wordView',
  ]);
});

for (const id of ['filmstrip', 'history']) {
  test(`mock on fails with invalidRequest naming ${id}, which isn't a tool`, async () => {
    await assert.rejects(mockBridge(`?mock&on=timeline,${id}`).request('mode'), {
      code: 'invalidRequest',
      message: `Invalid on: "${id}" isn't a tool.`,
    });
  });
}

test('mock setTool on answers {}, then sends modeChanged with the tool on in the mode\'s reply', async () => {
  const bridge = mockBridge('?mock&mode=product&off=notes');
  const changed = nextEvent(bridge, 'modeChanged');

  const reply = await bridge.request('setTool', { tool: 'ranges', on: true });
  await changed;

  assert.deepEqual([reply, (await bridge.request('mode')).on.toSorted()], [
    {},
    [
      'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'onlineDrafts', 'pdfView', 'plainReplies',
      'plainStatus', 'quickLook', 'ranges', 'readingView', 'renderedMarkdown', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText',
      'sitePictures', 'sitePreview', 'slidesView', 'spreadsheetView', 'startPreview', 'svgCompare', 'tableView', 'taskCommits', 'translationsView', 'unsaved',
      'versionNotes', 'wordView',
    ],
  ]);
});

test('mock setTool off answers {}, then sends modeChanged with the tool off in the mode\'s reply, after on', async () => {
  const bridge = mockBridge('?mock&mode=product&on=renderedMarkdown,ranges');
  const changed = nextEvent(bridge, 'modeChanged');

  const reply = await bridge.request('setTool', { tool: 'renderedMarkdown', on: false });
  await changed;

  assert.deepEqual([reply, (await bridge.request('mode')).on.toSorted()], [
    {},
    [
      'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'notes', 'onlineDrafts', 'pdfView',
      'plainReplies', 'plainStatus', 'quickLook', 'ranges', 'readingView', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText', 'sitePictures',
      'sitePreview', 'slidesView', 'spreadsheetView', 'startPreview', 'svgCompare', 'tableView', 'taskCommits', 'translationsView', 'unsaved', 'versionNotes',
      'wordView',
    ],
  ]);
});

test('mock setTool keeps the last value set for a tool', async () => {
  const bridge = mockBridge('?mock');

  await bridge.request('setTool', { tool: 'svgCompare', on: true });
  await bridge.request('setTool', { tool: 'svgCompare', on: false });
  await bridge.request('setTool', { tool: 'imageCompare', on: false });
  await bridge.request('setTool', { tool: 'imageCompare', on: true });
  const { on } = await bridge.request('mode');
  // the modeChanged events fire on a timer, after which the next test's bridge would receive them
  await new Promise((done) => setTimeout(done));

  assert.deepEqual([on.includes('svgCompare'), on.includes('imageCompare')], [false, true]);
});

test('mock modesSaveError fails setTool with modesFailed and sends no modeChanged', async () => {
  const bridge = mockBridge('?mock&off=notes&modesSaveError');
  const events = [];
  bridge.onEvent((event) => events.push(event.type));

  await assert.rejects(bridge.request('setTool', { tool: 'notes', on: true }), {
    code: 'modesFailed',
    message:
      'Invalid /Users/you/Library/Application Support/io.github.trenchrun.heres/modes.json: couldn\'t be written: ' +
      'You don’t have permission to save the file “modes.json” in the folder “io.github.trenchrun.heres”.',
  });
  await settled();
  assert.deepEqual([events, (await bridge.request('mode')).on.includes('notes')], [[], false]);
});

test('mock takeNavigation returns the URL\'s commit and file once, then nothing', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt');

  const replies = [await bridge.request('takeNavigation'), await bridge.request('takeNavigation')];

  assert.deepEqual(replies, [{ commit: '16c33b17543517e10cdb58d18be3b1380048dcf5', file: 'src/util.txt' }, {}]);
});

test('mock takeNavigation returns a commit without a file when the URL names none', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5');

  assert.deepEqual(await bridge.request('takeNavigation'), { commit: '16c33b17543517e10cdb58d18be3b1380048dcf5' });
});

test('mock takeNavigation returns the URL\'s lines as new lines', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt&lines=3-5');

  assert.deepEqual(await bridge.request('takeNavigation'), {
    commit: '16c33b17543517e10cdb58d18be3b1380048dcf5',
    file: 'src/util.txt',
    lines: { side: 'new', start: 3, end: 5 },
  });
});

test('mock takeNavigation returns old lines for side=old', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt&lines=3-5&side=old');

  assert.deepEqual((await bridge.request('takeNavigation')).lines, { side: 'old', start: 3, end: 5 });
});

test('mock takeNavigation reads a single line as a range of one', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt&lines=7');

  assert.deepEqual((await bridge.request('takeNavigation')).lines, { side: 'new', start: 7, end: 7 });
});

test('mock takeNavigation ignores lines without a file', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&lines=3-5');

  assert.deepEqual(await bridge.request('takeNavigation'), { commit: '16c33b17543517e10cdb58d18be3b1380048dcf5' });
});

test('mock takeNavigation fails naming lines when they are malformed', async () => {
  for (const lines of ['0', '3-', 'a', '5-3', '1-2-3']) {
    const bridge = mockBridge(`?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt&lines=${lines}`);

    await assert.rejects(bridge.request('takeNavigation'), { code: 'invalidRequest', message: /^Invalid lines: / }, `lines=${lines}`);
  }
});

test('mock takeNavigation fails naming side when it is neither old nor new', async () => {
  const bridge = mockBridge('?mock&navigate=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/util.txt&lines=3&side=left');

  await assert.rejects(bridge.request('takeNavigation'), { code: 'invalidRequest', message: /^Invalid side: / });
});

test('mock takeNavigation returns the uncommitted changes once for navigate=uncommitted', async () => {
  const bridge = mockBridge('?mock&navigate=uncommitted');

  const replies = [await bridge.request('takeNavigation'), await bridge.request('takeNavigation')];

  assert.deepEqual(replies, [{ uncommitted: true }, {}]);
});

test('mock takeNavigation returns the uncommitted changes with the URL\'s file and lines', async () => {
  const bridge = mockBridge('?mock&navigate=uncommitted&file=src/app/main.txt&lines=2-3');

  assert.deepEqual(await bridge.request('takeNavigation'), {
    uncommitted: true,
    file: 'src/app/main.txt',
    lines: { side: 'new', start: 2, end: 3 },
  });
});

test('mock takeNavigation returns old uncommitted lines for side=old', async () => {
  const bridge = mockBridge('?mock&navigate=uncommitted&file=src/app/main.txt&lines=2&side=old');

  assert.deepEqual((await bridge.request('takeNavigation')).lines, { side: 'old', start: 2, end: 2 });
});

test('mock takeNavigation to the uncommitted changes fails naming side when it is neither old nor new', async () => {
  const bridge = mockBridge('?mock&navigate=uncommitted&file=src/app/main.txt&lines=2&side=left');

  await assert.rejects(bridge.request('takeNavigation'), { code: 'invalidRequest', message: /^Invalid side: / });
});

test('mock takeNavigation returns a commit range with its base, file and lines', async () => {
  const bridge = mockBridge(
    '?mock&navigate=35ed2a33fc79326a025f16bac3cb12d1437b2042&base=16c33b17543517e10cdb58d18be3b1380048dcf5&file=src/helpers.txt&lines=4&side=old',
  );

  assert.deepEqual(await bridge.request('takeNavigation'), {
    commit: '35ed2a33fc79326a025f16bac3cb12d1437b2042',
    base: '16c33b17543517e10cdb58d18be3b1380048dcf5',
    file: 'src/helpers.txt',
    lines: { side: 'old', start: 4, end: 4 },
  });
});

test('mock takeNavigation returns a working-tree range with its base, file and lines', async () => {
  const bridge = mockBridge('?mock&navigate=uncommitted&base=16c33b17543517e10cdb58d18be3b1380048dcf5&file=big.txt&lines=2-3');

  assert.deepEqual(await bridge.request('takeNavigation'), {
    uncommitted: true,
    base: '16c33b17543517e10cdb58d18be3b1380048dcf5',
    file: 'big.txt',
    lines: { side: 'new', start: 2, end: 3 },
  });
});

test('mock takeNavigation fails naming base when it is not a full hash', async () => {
  for (const base of ['16c33b17', 'v0.1', '16C33B17543517E10CDB58D18BE3B1380048DCF5']) {
    const bridge = mockBridge(`?mock&navigate=uncommitted&base=${base}`);

    await assert.rejects(
      bridge.request('takeNavigation'),
      { code: 'invalidRequest', message: 'Invalid base: expected a full hash of 40 or 64 lowercase hexadecimal characters.' },
      `base=${base}`,
    );
  }
});

test('mock takeNavigation returns nothing without a navigate parameter', async () => {
  assert.deepEqual(await mockBridge().request('takeNavigation'), {});
});

test('mock takeNavigation returns the set\'s recorded note set once for notes, then nothing', async () => {
  const bridge = mockBridge('?mock&notes');

  const replies = [await bridge.request('takeNavigation'), await bridge.request('takeNavigation')];

  assert.deepEqual(replies, [{ notes: loadFixtures('scripted-notes') }, {}]);
});

test('mock takeNavigation reads a note set missing from test/fixtures from dev-fixtures', async () => {
  const notes = { version: 1, notes: [{ uncommitted: true, text: 'Local.' }] };
  const bridge = mockBridge('?mock=local&notes', servedFiles({ 'dev-fixtures/local-notes.json': notes }));

  assert.deepEqual(await bridge.request('takeNavigation'), { notes });
});

test('mock takeNavigation fails naming the files it looked for when the set has no note set', async () => {
  await assert.rejects(mockBridge('?mock=local&notes', servedFiles({})).request('takeNavigation'), {
    code: 'invalidFixtures',
    message: 'No note set for "local": looked for test/fixtures/local-notes.json and dev-fixtures/local-notes.json.',
  });
});

test('mock takeNavigation fails naming the file of a note set without version 1 and a notes array', async () => {
  const bridge = mockBridge('?mock=local&notes', servedFiles({ 'test/fixtures/local-notes.json': { version: 2, notes: [] } }));

  await assert.rejects(bridge.request('takeNavigation'), {
    code: 'invalidFixtures',
    message: 'test/fixtures/local-notes.json: expected version 1 with a notes array.',
  });
});

test('mock takeNavigation fails for notes with navigate', async () => {
  await assert.rejects(mockBridge('?mock&notes&navigate=uncommitted').request('takeNavigation'), {
    code: 'invalidRequest',
    message: 'Use ?navigate or ?notes, not both.',
  });
});

test('mock setSelection replies with nothing and keeps the last report as heres.lastSelection', async () => {
  const bridge = mockBridge();
  const report = {
    commit: '16c33b17543517e10cdb58d18be3b1380048dcf5',
    parent: 'empty',
    file: { path: 'src/util.txt', oldPath: null },
    lines: [{ kind: '+', old: null, new: 1, text: 'util' }],
    truncated: false,
  };

  const reply = await bridge.request('setSelection', { commit: null, parent: null, file: null, lines: [], truncated: false });
  await bridge.request('setSelection', report);

  assert.deepEqual({ reply, last: globalThis.heres.lastSelection }, { reply: {}, last: report });
});

test('mock sendSelection replies with nothing and keeps the sent report as heres.lastSent', async () => {
  const bridge = mockBridge();
  const report = {
    commit: '16c33b17543517e10cdb58d18be3b1380048dcf5',
    parent: 'empty',
    file: { path: 'src/util.txt', oldPath: null },
    lines: [{ kind: '+', old: null, new: 1, text: 'util' }],
    truncated: false,
  };

  const reply = await bridge.request('sendSelection', report);

  assert.deepEqual({ reply, last: globalThis.heres.lastSent }, { reply: {}, last: report });
});

test('mock sendError fails sendSelection with selectionFailed', async () => {
  const report = { commit: '16c33b17543517e10cdb58d18be3b1380048dcf5', parent: 'empty', file: null, lines: [], truncated: false };

  await assert.rejects(mockBridge('?mock&sendError').request('sendSelection', report), { code: 'selectionFailed' });
});

test('mock setReview and sendReview reply with nothing and keep their params as heres.lastReview and heres.lastReviewSent', async () => {
  const bridge = mockBridge();

  const replies = [await bridge.request('setReview', { review: null, drafts: 1 }), await bridge.request('sendReview', sentReview)];

  assert.deepEqual(
    { replies, lastReview: globalThis.heres.lastReview, lastReviewSent: globalThis.heres.lastReviewSent },
    { replies: [{}, {}], lastReview: { review: null, drafts: 1 }, lastReviewSent: sentReview },
  );
});

test('mock cloud requests find a claude, send, and keep the send\'s params and the opened session in heres', async () => {
  const bridge = mockBridge();
  const session = 'session_01PawsClawsGallery7Kx2';
  const params = { session, message: 'The user wrote these review comments in Heres.' };

  const replies = [await bridge.request('claudeCommand'), await bridge.request('sendToCloud', params), await bridge.request('openCloudSession', { session })];

  assert.deepEqual(
    { replies, lastCloudSend: globalThis.heres.lastCloudSend, lastAction: globalThis.heres.lastAction },
    { replies: [{ found: true }, {}, {}], lastCloudSend: params, lastAction: session },
  );
});

test('mock claudeCommand=missing finds no claude', async () => {
  assert.deepEqual(await mockBridge('?mock&claudeCommand=missing').request('claudeCommand'), { found: false });
});

for (const [value, code] of [['gone', 'cloudSessionGone'], ['unknown', 'cloudSendUnknown'], ['failed', 'cloudSendFailed']]) {
  test(`mock cloudSend=${value} fails sendToCloud with ${code} and keeps no send`, async () => {
    const bridge = mockBridge(`?mock&cloudSend=${value}`);

    await assert.rejects(bridge.request('sendToCloud', { session: 'session_01PawsClawsGallery7Kx2', message: 'Fix it.' }), { code });
    assert.equal(globalThis.heres.lastCloudSend, undefined);
  });
}

test('mock reviewError fails setReview and sendReview with reviewFailed', async () => {
  const bridge = mockBridge('?mock&reviewError');

  await assert.rejects(bridge.request('setReview', { review: null, drafts: 1 }), { code: 'reviewFailed' });
  await assert.rejects(bridge.request('sendReview', sentReview), { code: 'reviewFailed' });
});

test('mock takeReplies replies with no batches before an agent replies', async () => {
  assert.deepEqual(await mockBridge().request('takeReplies'), { replies: [] });
});

test('mock agent edits the working tree one delay after a Send Review, then replies to each sent comment in one batch, taken once', async () => {
  const bridge = mockBridge('?mock&agent');
  const events = [];
  bridge.onEvent((event) => events.push(event.type));
  const workingTree = nextEvent(bridge, 'workingTree');
  const replied = nextEvent(bridge, 'replies');
  const before = await bridge.request('uncommitted');

  await bridge.request('sendReview', sentReview);
  await workingTree;
  const after = await bridge.request('uncommitted');
  await replied;
  const taken = [await bridge.request('takeReplies'), await bridge.request('takeReplies')];

  assert.deepEqual({ events, uncommitted: [before, after], taken }, {
    events: ['workingTree', 'replies'],
    uncommitted: [recorded(scripted, 'uncommitted'), recorded(edited, 'uncommitted')],
    taken: [
      {
        replies: [
          {
            review: sentReview.review.id,
            replies: [
              { comment: 2, text: 'Done: changed as asked.', addressed: true },
              { comment: 3, text: 'Left as is: this is intended.', addressed: false },
            ],
          },
        ],
      },
      { replies: [] },
    ],
  });
});

test('mock agent\'s edit keeps replaying the first recording for a working-tree request the edited one lacks', async () => {
  const bridge = mockBridge('?mock&agent');
  const replied = nextEvent(bridge, 'replies');
  const { change } = recordedDiff(scripted, 'Edit main', 'src/app/main.txt');
  const params = { ids: [change.oldBlob, change.newBlob] };

  await bridge.request('sendReview', sentReview);
  await nextEvent(bridge, 'workingTree');
  const reply = await bridge.request('blobs', params);
  await replied;

  assert.deepEqual(reply, recorded(scripted, 'blobs', params));
});

test('mock agent replies without editing the working tree when the set has no edited recording', async () => {
  const fixtures = { version: 1, name: 'local', requests: [] };
  const bridge = mockBridge('?mock=local&agent', servedFiles({ 'test/fixtures/local.json': fixtures }));
  const events = [];
  bridge.onEvent((event) => events.push(event.type));

  await bridge.request('sendReview', sentReview);
  await nextEvent(bridge, 'replies');

  assert.deepEqual(events, ['replies']);
});

test('mock commitReplies answers comments 1 and 2 of the review whose code it is asked for, in one commit', async () => {
  const commits = parseCommitReplies(await mockBridge('?mock&commitReplies').request('commitReplies', { code: 'a1b2', since: 1700000000 }));
  const { batches, hashes } = newReplies(sentReview.review, commits, []);

  assert.deepEqual([hashes.length, batches.map(({ replies }) => replies.map(({ comment, addressed }) => [comment, addressed]))], [1, [[[1, true], [2, true]]]]);
});

test('mock commitReplies finds no commit without ?commitReplies', async () => {
  assert.deepEqual(await mockBridge().request('commitReplies', { code: 'a1b2', since: 1700000000 }), { log: '' });
});

test('mock combinedDrafts replays the recorded check, and fails with ?combinedError', async () => {
  const { params, reply } = website.requests.find((request) => request.kind === 'combinedDrafts');

  assert.deepEqual(await mockBridge('?mock=website').request('combinedDrafts', params), reply.data);
  await assert.rejects(mockBridge('?mock=website&combinedError').request('combinedDrafts', params), /Git took too long and was stopped\./);
});

const STATUS_NOW = Date.parse('2026-12-03T14:30:00Z');
const ago = (minutes) => new Date(STATUS_NOW - minutes * 60_000).toISOString().replace('.000Z', 'Z');
const mockSession = (worktree, state, sinceAgo, atAgo = sinceAgo, task = null) => ({ worktree, state, since: ago(sinceAgo), at: ago(atAgo), task });
const MOCK_TASK = 'agent-status step 3/4: Statuses and their settings on the page';

function statusBridge(search) {
  return createBridge(new URL(search, page), { fetch: readWebFile, agentDelay: 0, now: () => STATUS_NOW });
}

test('mock activity replies with the time ?activity seconds before page load, else null', async () => {
  assert.deepEqual(await mockBridge().request('activity'), { lastActivity: null });
  assert.deepEqual(await statusBridge('?mock&activity=120').request('activity'), { lastActivity: STATUS_NOW / 1000 - 120 });
});

test('mock activity keeps its time as the clock moves on', async () => {
  let now = STATUS_NOW;
  const bridge = createBridge(new URL('?mock&activity=120', page), { fetch: readWebFile, now: () => now });
  const first = await bridge.request('activity');
  now += 60_000;

  assert.deepEqual([first, await bridge.request('activity')], [{ lastActivity: STATUS_NOW / 1000 - 120 }, { lastActivity: STATUS_NOW / 1000 - 120 }]);
});

test('mock activity fails for ?activity that isn\'t whole seconds', async () => {
  await assert.rejects(statusBridge('?mock&activity=soon').request('activity'), /Invalid activity: expected whole seconds/);
});

test('mock agentStatus without sessions replies with no sessions', async () => {
  assert.deepEqual(await mockBridge().request('agentStatus'), { sessions: [] });
});

for (const state of ['working', 'needsYou', 'done', 'idle']) {
  test(`mock sessions=${state} gives the shown worktree that state with a task, x needing you and y done in two sessions`, async () => {
    const bridge = statusBridge(`?mock&sessions=${state}`);
    const changed = nextEvent(bridge, 'agentStatus');

    const reply = await bridge.request('agentStatus');
    await changed;

    assert.deepEqual(reply, {
      sessions: [
        mockSession('/fixtures/scripted', state, 25, 1, MOCK_TASK),
        mockSession('/fixtures/x', 'needsYou', 4),
        mockSession('/fixtures/y', 'done', 60),
        mockSession('/fixtures/y', 'done', 180),
      ],
    });
  });
}

test('mock sessions=others gives no session in the shown worktree, and x and y needing you', async () => {
  const bridge = statusBridge('?mock&sessions=others');
  const changed = nextEvent(bridge, 'agentStatus');

  const reply = await bridge.request('agentStatus');
  await changed;

  assert.deepEqual(reply, { sessions: [mockSession('/fixtures/x', 'needsYou', 4), mockSession('/fixtures/y', 'needsYou', 2)] });
});

test('mock sessions sends one agentStatus event one delay after the first request, with x then working since the change', async () => {
  const bridge = statusBridge('?mock&sessions=others');
  const events = [];
  bridge.onEvent((event) => events.push(event.type));
  const changed = nextEvent(bridge, 'agentStatus');

  await bridge.request('agentStatus');
  await changed;
  const after = await bridge.request('agentStatus');
  await new Promise((done) => setTimeout(done, 0));

  assert.deepEqual({ events, after }, {
    events: ['agentStatus'],
    after: { sessions: [mockSession('/fixtures/x', 'working', 0), mockSession('/fixtures/y', 'needsYou', 2)] },
  });
});

test('mock sessions=squashed adds a working session in the squashed worktree to the working case\'s', async () => {
  const bridge = statusBridge('?mock&sessions=squashed');
  const changed = nextEvent(bridge, 'agentStatus');

  const reply = await bridge.request('agentStatus');
  await changed;

  assert.deepEqual(reply, {
    sessions: [
      mockSession('/fixtures/scripted', 'working', 25, 1, MOCK_TASK),
      mockSession('/fixtures/x', 'needsYou', 4),
      mockSession('/fixtures/y', 'done', 60),
      mockSession('/fixtures/y', 'done', 180),
      mockSession('/fixtures/squashed', 'working', 10),
    ],
  });
});

test('mock sessions in the website set put the shown worktree, x, y and squashed sessions in its own folders', async () => {
  const bridge = statusBridge('?mock=website&sessions=squashed');
  const changed = nextEvent(bridge, 'agentStatus');

  const reply = await bridge.request('agentStatus');
  await changed;

  assert.deepEqual(reply, {
    sessions: [
      mockSession('/fixtures/website', 'working', 25, 1, MOCK_TASK),
      mockSession('/fixtures/new-pricing-page', 'needsYou', 4),
      mockSession('/fixtures/bright-running-fox', 'done', 60),
      mockSession('/fixtures/bright-running-fox', 'done', 180),
      mockSession('/fixtures/quiet-river', 'working', 10),
    ],
  });
});

test('mock sessions with an unknown case fails agentStatus, naming sessions', async () => {
  await assert.rejects(statusBridge('?mock&sessions=asleep').request('agentStatus'), {
    code: 'invalidRequest',
    message: 'Invalid sessions: expected working, needsYou, done, idle, others or squashed.',
  });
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

test('mock removeWorktree replies that the worktree was removed', async () => {
  const params = { path: '/fixtures/squashed', head: 'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77', agentSession: false };

  assert.deepEqual(await mockBridge().request('removeWorktree', params), { removed: true });
});

test('mock actionError=remove fails removeWorktree with git\'s refusal naming the worktree', async () => {
  const params = { path: '/fixtures/squashed', head: 'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77', agentSession: false };

  await assert.rejects(mockBridge('?mock&actionError=remove').request('removeWorktree', params), {
    code: 'gitFailed',
    message: "fatal: '/fixtures/squashed' contains modified or untracked files, use --force to delete it",
  });
});

const cleanUpParams = {
  worktrees: [
    { path: '/fixtures/squashed', head: 'c85b346f0516a1ec1b5e3d0b7d6e3792524deb77' },
    { path: '/fixtures/stale', head: '90f7e0162aba2c113d4411f319351168df4939b2' },
  ],
  branches: [{ name: 'refs/heads/b', tip: 'febaf12d9f043d73cdbfc76f80860e1a948aea25' }],
};

test('mock cleanUp removes every worktree and deletes every branch', async () => {
  assert.deepEqual(await mockBridge().request('cleanUp', cleanUpParams), {
    worktrees: [
      { path: '/fixtures/squashed', error: null },
      { path: '/fixtures/stale', error: null },
    ],
    branches: [{ name: 'refs/heads/b', tip: 'febaf12d9f043d73cdbfc76f80860e1a948aea25', error: null }],
  });
});

test('mock actionError=cleanUp fails the first item with git\'s refusal and the rest succeed', async () => {
  assert.deepEqual(await mockBridge('?mock&actionError=cleanUp').request('cleanUp', cleanUpParams), {
    worktrees: [
      { path: '/fixtures/squashed', error: "fatal: '/fixtures/squashed' contains modified or untracked files, use --force to delete it" },
      { path: '/fixtures/stale', error: null },
    ],
    branches: [{ name: 'refs/heads/b', tip: 'febaf12d9f043d73cdbfc76f80860e1a948aea25', error: null }],
  });
});

test('mock actionError=cleanUp fails the first branch with git\'s refusal when no worktree is removed', async () => {
  const params = { worktrees: [], branches: cleanUpParams.branches };

  assert.deepEqual(await mockBridge('?mock&actionError=cleanUp').request('cleanUp', params), {
    worktrees: [],
    branches: [
      { name: 'refs/heads/b', tip: 'febaf12d9f043d73cdbfc76f80860e1a948aea25', error: "error: Cannot delete branch 'b' checked out at '/fixtures/b'" },
    ],
  });
});

const scriptedHead = recorded(scripted, 'refs').head.trim();
const switchParams = (target, pull = false) => ({ head: { branch: 'refs/heads/main', commit: scriptedHead }, target, pull, agentSession: false });
const toB = { branch: 'refs/heads/b', tip: 'febaf12d9f043d73cdbfc76f80860e1a948aea25' };

test('mock tracks replays the recorded tracks of every branch', async () => {
  assert.deepEqual(await mockBridge().request('tracks'), recorded(scripted, 'tracks'));
});

test('mock tracks with a branch replies with only that branch\'s line', async () => {
  const bridge = mockBridge();

  assert.deepEqual(
    [await bridge.request('tracks', { branch: 'refs/heads/b' }), await bridge.request('tracks', { branch: 'refs/heads/feature/a' })],
    [{ tracks: 'refs/heads/b\0behind 3\n' }, { tracks: 'refs/heads/feature/a\0\n' }],
  );
});

test('mock tracks with a branch it doesn\'t list replies with nothing, as for-each-ref does', async () => {
  assert.deepEqual(await mockBridge().request('tracks', { branch: 'refs/heads/none' }), { tracks: '' });
});

test('mock switchBranch replies that it switched to a local branch, or to the local branch of a remote or new one', async () => {
  const bridge = mockBridge();
  const replies = await Promise.all([
    bridge.request('switchBranch', switchParams(toB, true)),
    bridge.request('switchBranch', switchParams({ remote: 'refs/remotes/origin/remote-only', tip: scriptedHead })),
    bridge.request('switchBranch', switchParams({ create: 'topic/new', start: scriptedHead })),
  ]);

  assert.deepEqual(replies, [
    { switched: true, branch: 'refs/heads/b' },
    { switched: true, branch: 'refs/heads/remote-only' },
    { switched: true, branch: 'refs/heads/topic/new' },
  ]);
});

test('mock createBranch replies with nothing', async () => {
  assert.deepEqual(await mockBridge().request('createBranch', { name: 'topic', start: scriptedHead }), {});
});

test('mock actionError=switch fails switchBranch with git\'s refusal of a branch checked out in another worktree', async () => {
  await assert.rejects(mockBridge('?mock&actionError=switch').request('switchBranch', switchParams({ branch: 'refs/heads/x', tip: scriptedHead })), {
    code: 'gitFailed',
    message: "fatal: 'x' is already used by worktree at '/fixtures/x'",
  });
});

test('mock actionError=createBranch fails createBranch with git\'s refusal of the name, and leaves switchBranch succeeding', async () => {
  const bridge = mockBridge('?mock&actionError=createBranch');

  await assert.rejects(bridge.request('createBranch', { name: 'a..b', start: scriptedHead }), (error) => {
    assert.equal(error.code, 'gitFailed');
    assert.match(error.message, /^fatal: 'a\.\.b' is not a valid branch name\nhint: /);
    return true;
  });
  assert.deepEqual(await bridge.request('switchBranch', switchParams(toB)), { switched: true, branch: 'refs/heads/b' });
});

test('mock switchReply=stashKept replies that the stash kept the changes, with git\'s multi-line message', async () => {
  const reply = await mockBridge('?mock&switchReply=stashKept').request('switchBranch', switchParams(toB));

  assert.deepEqual(
    { ...reply, stash: { ...reply.stash, message: /\n/.test(reply.stash.message) } },
    { switched: true, branch: 'refs/heads/b', stash: { restored: false, name: 'stash@{0}', message: true } },
  );
});

test('mock switchReply=pullFailed and hookFailed reply with the switch and git\'s multi-line message', async () => {
  const replies = await Promise.all(
    ['pullFailed', 'hookFailed'].map((name) => mockBridge(`?mock&switchReply=${name}`).request('switchBranch', switchParams(toB, true))),
  );

  assert.deepEqual(
    replies.map(({ pullError, hookError, ...rest }) => ({ ...rest, pullError: /\n/.test(pullError), hookError: /\n/.test(hookError) })),
    [
      { switched: true, branch: 'refs/heads/b', pullError: true, hookError: false },
      { switched: true, branch: 'refs/heads/b', pullError: false, hookError: true },
    ],
  );
});

test('mock switchReply with an unknown outcome fails switchBranch, naming switchReply', async () => {
  await assert.rejects(mockBridge('?mock&switchReply=other').request('switchBranch', switchParams(toB)), {
    code: 'invalidRequest',
    message: 'Invalid switchReply: expected stashKept, pullFailed or hookFailed.',
  });
});

const getBackParams = { head: { branch: 'refs/heads/main', commit: scriptedHead }, source: scriptedHead, label: 'a version', agentSession: false };

test('mock getBack replies that it got the version back, nothing set aside, with an Undo id; undoGetBack then has no stash', async () => {
  const bridge = mockBridge();

  assert.deepEqual(await bridge.request('getBack', getBackParams), { gotBack: true, stash: null, undo: 'mock-undo' });
  assert.deepEqual(await bridge.request('undoGetBack', { undo: 'mock-undo' }), { stash: null });
});

test('mock getBackReply=stashed sets the changes aside, and undoGetBack restores them', async () => {
  const bridge = mockBridge('?mock&getBackReply=stashed');

  assert.deepEqual(await bridge.request('getBack', getBackParams), { gotBack: true, stash: 'stash@{0}', undo: 'mock-undo' });
  assert.deepEqual(await bridge.request('undoGetBack', { undo: 'mock-undo' }), { stash: { restored: true } });
});

test('mock getBackReply=kept keeps the files as versions, replying with the time of the version before, and undoGetBack has no stash', async () => {
  const bridge = createBridge(new URL('?mock&getBackReply=kept', page), { fetch: readWebFile, actionDelay: 0, agentDelay: 0, now: () => 1_800_000_000_500 });

  assert.deepEqual(await bridge.request('getBack', getBackParams), { gotBack: true, stash: null, undo: 'mock-undo', before: 1_800_000_000 });
  assert.deepEqual(await bridge.request('undoGetBack', { undo: 'mock-undo' }), { stash: null });
});

test('mock getBackReply=kept with actionError=undoGetBack refuses Undo without naming a stash', async () => {
  await assert.rejects(mockBridge('?mock&getBackReply=kept&actionError=undoGetBack').request('undoGetBack', { undo: 'mock-undo' }), {
    code: 'gitFailed',
    message: 'Files changed since Heres got the version back.',
  });
});

test('mock getBackReply=cancelled replies that the sheet cancelled it', async () => {
  assert.deepEqual(await mockBridge('?mock&getBackReply=cancelled').request('getBack', getBackParams), { gotBack: false });
});

test('mock getBackReply with an unknown reply fails getBack, naming getBackReply', async () => {
  await assert.rejects(mockBridge('?mock&getBackReply=other').request('getBack', getBackParams), {
    code: 'invalidRequest',
    message: 'Invalid getBackReply: expected clean, stashed, kept or cancelled.',
  });
});

test('mock actionError=getBack and undoGetBack fail each with its refusal, leaving the other succeeding', async () => {
  const failingGetBack = mockBridge('?mock&actionError=getBack');
  const failingUndo = mockBridge('?mock&actionError=undoGetBack');

  await assert.rejects(failingGetBack.request('getBack', getBackParams), {
    code: 'gitFailed',
    message: 'Ignored files are where this version writes: build/.',
  });
  assert.deepEqual(await failingGetBack.request('undoGetBack', { undo: 'mock-undo' }), { stash: null });
  assert.deepEqual(await failingUndo.request('getBack', getBackParams), { gotBack: true, stash: null, undo: 'mock-undo' });
  await assert.rejects(failingUndo.request('undoGetBack', { undo: 'mock-undo' }), {
    code: 'gitFailed',
    message: 'Files changed since Heres got the version back. Your earlier changes are in stash@{0}.',
  });
});

test('mock saveCopy replies with a saved id and the default name, and revealSaved with nothing', async () => {
  const bridge = mockBridge();

  assert.deepEqual(await bridge.request('saveCopy', { commit: scriptedHead, name: 'scripted-1234567.zip' }), {
    saved: 'mock-saved',
    name: 'scripted-1234567.zip',
  });
  assert.deepEqual(await bridge.request('revealSaved', { saved: 'mock-saved' }), {});
});

test('mock actionError=saveCopy fails saveCopy with its refusal', async () => {
  await assert.rejects(mockBridge('?mock&actionError=saveCopy').request('saveCopy', { commit: scriptedHead, name: 'a.zip' }), {
    code: 'gitFailed',
    message: 'The saved file is no longer there.',
  });
});

test('mock getBack leaves the recorded replies as they were', async () => {
  const bridge = mockBridge();
  const before = await Promise.all([bridge.request('log', { scope: 'all' }), bridge.request('uncommitted', {})]);
  await bridge.request('getBack', getBackParams);

  assert.deepEqual(await Promise.all([bridge.request('log', { scope: 'all' }), bridge.request('uncommitted', {})]), before);
});

test('mock download succeeds with nothing', async () => {
  const [{ hash, parents }] = commits;

  assert.deepEqual(await mockBridge().request('download', { hash, parent: parents[0] }), {});
});

test('mock actionError=download fails download with git\'s message naming the unreachable remote', async () => {
  const [{ hash, parents }] = commits;

  await assert.rejects(mockBridge('?mock&actionError=download').request('download', { hash, parent: parents[0] }), (error) => {
    assert.equal(error.code, 'gitFailed');
    assert.match(error.message, /^fatal: unable to access 'https:\/\/\S+': /);
    return true;
  });
});

test('mock notDownloaded fails changes with contentsNotDownloaded until a download of that hash and parent', async () => {
  const [first, second] = commits.map(({ hash, parents }) => ({ hash, parent: parents[0] ?? 'empty' }));
  const bridge = mockBridge('?mock&notDownloaded');
  const outcome = (params) => bridge.request('changes', params).then((data) => data, (error) => error.code);

  const before = await outcome(first);
  await bridge.request('download', first);

  assert.deepEqual([before, await outcome(first), await outcome(second)], [
    'contentsNotDownloaded',
    recorded(scripted, 'changes', first),
    'contentsNotDownloaded',
  ]);
});

test('mock notDownloaded keeps failing changes after a failed download', async () => {
  const [{ hash, parents }] = commits;
  const bridge = mockBridge('?mock&notDownloaded&actionError=download');

  await assert.rejects(bridge.request('download', { hash, parent: parents[0] }));

  await assert.rejects(bridge.request('changes', { hash, parent: parents[0] }), { code: 'contentsNotDownloaded' });
});

test('mock aheadBehind=0,3 replaces the recorded counts', async () => {
  const data = await mockBridge('?mock&aheadBehind=0,3').request('aheadBehind', { upstream: 'refs/remotes/origin/main' });

  assert.deepEqual(data, { counts: '0\t3\n' });
});

test('the mock bridge replays the recorded uncommitted changes', async () => {
  assert.deepEqual(await mockBridge().request('uncommitted'), recorded(scripted, 'uncommitted'));
});

test('mock clean answers uncommitted with the recorded HEAD and no changes', async () => {
  const data = await mockBridge('?mock&clean').request('uncommitted');

  assert.deepEqual(data, { head: recorded(scripted, 'uncommitted').head, status: '', diffIndex: '' });
});

test('mock clean replays the recorded uncommitted changes against a base', async () => {
  const params = { base: '16c33b17543517e10cdb58d18be3b1380048dcf5' };

  assert.deepEqual(await mockBridge('?mock&clean').request('uncommitted', params), recorded(scripted, 'uncommitted', params));
});

test('mock uncommittedError fails uncommitted with the timeout code and message', async () => {
  await assert.rejects(mockBridge('?mock&uncommittedError').request('uncommitted'), {
    code: 'timeout',
    message: 'Git took too long and was stopped.',
  });
});

test('mock settings replies with the recorded settings reply, whatever set mock names', async () => {
  await withStorage(async () => {
    assert.deepEqual(await settingsBridge('?mock=other').request('settings'), defaultSettings);
  });
});

test('mock setSettings merges into the stored values and replies with them, which settings returns after a reload', async () => {
  await withStorage(async () => {
    const bridge = settingsBridge();

    await bridge.request('setSettings', { links: false });
    const reply = await bridge.request('setSettings', { sizeLimit: 6000 });
    const reloaded = await settingsBridge().request('settings');

    const expected = withSettings({ links: false, sizeLimit: 6000 });
    assert.deepEqual({ reply, reloaded }, { reply: expected, reloaded: expected });
  });
});

test('mock resetSettings clears the stored values and replies with the recorded ones', async () => {
  await withStorage(async () => {
    const bridge = settingsBridge();
    await bridge.request('setSettings', { quotedLines: false });

    const reply = await bridge.request('resetSettings');
    const reloaded = await settingsBridge().request('settings');

    assert.deepEqual({ reply, reloaded }, { reply: defaultSettings, reloaded: defaultSettings });
  });
});

test('mock settingsError fails settings with settingsFailed, naming sizeLimit in settings.json, until a resetSettings', async () => {
  await withStorage(async () => {
    const bridge = settingsBridge('?mock&settingsError');

    await assert.rejects(bridge.request('settings'), (error) => {
      assert.equal(error.code, 'settingsFailed');
      assert.match(error.message, /sizeLimit in .*settings\.json/);
      return true;
    });
    await bridge.request('resetSettings');
    assert.deepEqual(await bridge.request('settings'), defaultSettings);
  });
});

test('mock saveError fails setSettings with settingsFailed', async () => {
  await withStorage(async () => {
    await assert.rejects(settingsBridge('?mock&saveError').request('setSettings', { links: false }), { code: 'settingsFailed' });
  });
});

test('mock skillsFailure gives every settings reply a skills failure message', async () => {
  await withStorage(async () => {
    const bridge = settingsBridge('?mock&skillsFailure');

    const replies = [await bridge.request('settings'), await bridge.request('setSettings', { links: false }), await bridge.request('resetSettings')];

    assert.deepEqual(
      replies.map((reply) => typeof reply.skillsFailure === 'string' && reply.skillsFailure.length > 0),
      [true, true, true],
    );
  });
});

const defaultModes = recorded(modes, 'modes');

// the reply's switches and choices of a mode as [id, value, customized], and whether the mode is customized
function modeTools(reply, modeId) {
  const mode = reply.modes.find((candidate) => candidate.id === modeId);
  const tools = mode.regions.flatMap((region) =>
    region.kind === 'choice' ? [[region.id, region.value, region.customized]] : region.tools.map((tool) => [tool.id, tool.on, tool.customized]),
  );
  return { customized: mode.customized, changed: tools.filter(([, , customized]) => customized) };
}

test('mock modes replies with the recorded modes reply', async () => {
  assert.deepEqual(await settingsBridge().request('modes'), defaultModes);
});

test('mock setDefaultMode stores the default, which the next modes reply holds', async () => {
  const bridge = settingsBridge();

  const reply = await bridge.request('setDefaultMode', { mode: 'product' });

  assert.deepEqual([reply.defaultMode, (await bridge.request('modes')).defaultMode], ['product', 'product']);
});

test('mock setTools marks a changed switch and its mode customized, and only that mode', async () => {
  const reply = await settingsBridge().request('setTools', { mode: 'product', changes: { notes: false, ranges: true } });

  assert.deepEqual([modeTools(reply, 'product'), modeTools(reply, 'engineering')], [
    { customized: true, changed: [['ranges', true, true], ['notes', false, true]] },
    { customized: false, changed: [] },
  ]);
});

test('mock setTools back to a default value clears its customized mark', async () => {
  const bridge = settingsBridge();
  await bridge.request('setTools', { mode: 'engineering', changes: { fetch: false } });

  const reply = await bridge.request('setTools', { mode: 'engineering', changes: { fetch: true } });

  assert.deepEqual(modeTools(reply, 'engineering'), { customized: false, changed: [] });
});

test('mock resetTools clears one mode\'s changes and keeps the other\'s', async () => {
  const bridge = settingsBridge();
  await bridge.request('setTools', { mode: 'engineering', changes: { fetch: false } });
  await bridge.request('setTools', { mode: 'product', changes: { notes: false } });

  const reply = await bridge.request('resetTools', { mode: 'product' });

  assert.deepEqual([modeTools(reply, 'engineering').customized, modeTools(reply, 'product').customized], [true, false]);
});

test('mock resetModes clears the default and every mode\'s changes', async () => {
  const bridge = settingsBridge();
  await bridge.request('setDefaultMode', { mode: 'product' });
  await bridge.request('setTools', { mode: 'engineering', changes: { fetch: false } });

  assert.deepEqual(await bridge.request('resetModes'), defaultModes);
});

test('mock setTools fails with invalidRequest for a key that isn\'t a tool, and setDefaultMode for an unknown mode', async () => {
  const bridge = settingsBridge();

  await assert.rejects(bridge.request('setTools', { mode: 'product', changes: { timeline: true } }), {
    code: 'invalidRequest',
    message: "Invalid changes.timeline: isn't a tool Heres knows.",
  });
  await assert.rejects(bridge.request('setDefaultMode', { mode: 'design' }), {
    code: 'invalidRequest',
    message: 'Invalid mode: expected engineering or product.',
  });
});

test('mock modesError fails modes and the writes with modesFailed, naming modes.json, until a resetModes', async () => {
  const bridge = settingsBridge('?mock&modesError');
  const unreadable = (error) => error.code === 'modesFailed' && /in .*\/modes\.json/.test(error.message);

  await assert.rejects(bridge.request('modes'), unreadable);
  await assert.rejects(bridge.request('setTools', { mode: 'product', changes: { notes: false } }), unreadable);
  await bridge.request('resetModes');
  assert.deepEqual(await bridge.request('modes'), defaultModes);
});

test('mock modesSaveError fails every modes write with modesFailed and still answers modes', async () => {
  const bridge = settingsBridge('?mock&modesSaveError');
  const writes = [
    ['setDefaultMode', { mode: 'product' }],
    ['setTools', { mode: 'product', changes: { notes: false } }],
    ['resetTools', { mode: 'product' }],
    ['resetModes', {}],
  ];

  const codes = await Promise.all(writes.map(([kind, params]) => bridge.request(kind, params).then(() => 'ok', (error) => error.code)));

  assert.deepEqual([codes, await bridge.request('modes')], [['modesFailed', 'modesFailed', 'modesFailed', 'modesFailed'], defaultModes]);
});

test('mock defaultMode sets the modes reply\'s default mode', async () => {
  const replies = await Promise.all(['engineering', 'product'].map((mode) => settingsBridge(`?mock&defaultMode=${mode}`).request('modes')));

  assert.deepEqual(replies.map((reply) => reply.defaultMode), ['engineering', 'product']);
});

test('mock setup answers found git where Heres stays, with the app\'s helpers', async () => {
  const { cloud, ...reply } = parseSetupReply(await settingsBridge().request('setup'));

  assert.deepEqual(reply, {
    git: { state: 'found', path: '/usr/bin/git' },
    location: 'stable',
    helpers: '/Applications/Heres.app/Contents/Helpers',
    updates: { automatic: true, version: '1.0.0', eligibility: 'canInstall' },
    claudeApp: { state: 'ready' },
  });
});

test('mock setup answers the message for a cloud session, ending with its section in a block, and the section\'s cost', async () => {
  const { cloud } = parseSetupReply(await settingsBridge().request('setup'));

  assert.match(cloud.message, /^Add the section below to this repository's CLAUDE\.md, .*\n\n```markdown\n## Cloud sessions\n\n.*\n```$/);
  assert.equal(cloud.tokens, 150);
});

test('mock updates sets the setup reply\'s eligibility', async () => {
  const eligibilities = [];
  for (const name of ['homebrew', 'unsigned', 'translocated', 'readOnly', 'notWritable']) {
    eligibilities.push(parseSetupReply(await settingsBridge(`?mock&updates=${name}`).request('setup')).updates.eligibility);
  }

  assert.deepEqual(eligibilities, ['homebrew', 'unsigned', 'translocated', 'readOnly', 'notWritable']);
});

test('mock setUpdateCheck answers the setup with the switch, which later setups keep', async () => {
  const bridge = settingsBridge('?mock&git=missing');

  const reply = parseSetupReply(await bridge.request('setUpdateCheck', { on: false }));

  assert.deepEqual([reply.updates.automatic, reply.git.state], [false, 'missing']);
  assert.equal((await bridge.request('setup')).updates.automatic, false);
  assert.equal((await bridge.request('setUpdateCheck', { on: true })).updates.automatic, true);
  assert.equal((await settingsBridge().request('setup')).updates.automatic, true);
});

test('mock updateCheckError fails setUpdateCheck with settingsFailed and leaves the switch', async () => {
  const bridge = settingsBridge('?mock&updateCheckError');

  await assert.rejects(bridge.request('setUpdateCheck', { on: false }), { code: 'settingsFailed', message: /./ });
  assert.equal((await bridge.request('setup')).updates.automatic, true);
});

test('mock checkForUpdates replies with nothing and keeps its kind as heres.lastAction, on either page', async () => {
  for (const bridge of [settingsBridge(), setupBridge()]) {
    globalThis.heres.lastAction = undefined;

    assert.deepEqual(await bridge.request('checkForUpdates'), {});
    assert.equal(globalThis.heres.lastAction, 'checkForUpdates');
  }
});

test('mock git and location set the setup reply\'s states', async () => {
  const states = [];
  for (const search of ['?mock&git=missing', '?mock&git=installing&location=translocated', '?mock&location=readOnly']) {
    const { git, location } = parseSetupReply(await settingsBridge(search).request('setup'));
    states.push([git.state, location]);
  }

  assert.deepEqual(states, [['missing', 'stable'], ['installing', 'translocated'], ['found', 'readOnly']]);
});

test('mock claudeStatus answers notConnected, with the terminal command and the /plugin commands to paste', async () => {
  const reply = parseClaudeStatus(await settingsBridge().request('claudeStatus'));

  assert.deepEqual([reply.state, reply.terminal], ['notConnected', 'claude plugin install heres --marketplace trenchrun/heres']);
  assert.equal(reply.pasteMessage, '/plugin marketplace add trenchrun/heres\n/plugin install heres@heres');
});

test('mock claude sets the status, with a version when installed and a message when failed', async () => {
  const replies = [];
  for (const state of ['notFound', 'notConnected', 'disabled', 'connected', 'failed']) {
    replies.push(parseClaudeStatus(await settingsBridge(`?mock&claude=${state}`).request('claudeStatus')));
  }

  assert.deepEqual(
    replies.map(({ state, version, message }) => [state, version, message === null ? null : typeof message]),
    [
      ['notFound', null, null],
      ['notConnected', null, null],
      ['disabled', '0.3.1-19a512511f84', null],
      ['connected', '0.3.1-19a512511f84', null],
      ['failed', null, 'string'],
    ],
  );
});

test('mock connectClaude connects by default, which the next status holds', async () => {
  const bridge = settingsBridge('?mock&claude=disabled');

  const reply = await bridge.request('connectClaude');

  assert.deepEqual([reply.cancelled, parseClaudeStatus(reply.status).state], [false, 'connected']);
  assert.equal((await bridge.request('claudeStatus')).state, 'connected');
});

test('mock connectReply=cancelled answers cancelled with the status unchanged', async () => {
  const bridge = settingsBridge('?mock&connectReply=cancelled');

  const reply = await bridge.request('connectClaude');

  assert.deepEqual([reply.cancelled, reply.status.state, (await bridge.request('claudeStatus')).state], [true, 'notConnected', 'notConnected']);
});

test('mock connectReply=differentCommand and failed fail with claudeFailed and leave the status', async () => {
  for (const [name, message] of [['differentCommand', /a command Heres didn't show you: .+\. Heres didn't accept it\./], ['failed', /github\.com/]]) {
    const bridge = settingsBridge(`?mock&connectReply=${name}`);

    await assert.rejects(bridge.request('connectClaude'), { code: 'claudeFailed', message }, name);
    assert.equal((await bridge.request('claudeStatus')).state, 'notConnected', name);
  }
});

test('mock connectClaude answers after the connect delay', async () => {
  const bridge = createBridge(new URL('?mock', settingsPage), { fetch: readWebFile, connectDelay: 20 });
  const started = Date.now();

  await bridge.request('connectClaude');

  assert.ok(Date.now() - started >= 15);
});

test('mock connectClaude refuses away from a place that stays, and without claude, as the app does', async () => {
  await assert.rejects(settingsBridge('?mock&location=translocated').request('connectClaude'), {
    code: 'cantConnectHere',
    message: "Heres is running from a place that won't stay. Quit Heres, drag it to Applications and open it from there.",
  });
  await assert.rejects(settingsBridge('?mock&claude=notFound').request('connectClaude'), { code: 'claudeNotFound', message: /^Claude Code wasn't found at / });
});

test('mock claudeApp sets the setup reply\'s Claude app state, ready by default', async () => {
  const states = [];
  for (const search of ['?mock', '?mock&claudeApp=notInstalled', '?mock&claudeApp=elsewhere']) {
    states.push(parseSetupReply(await settingsBridge(search).request('setup')).claudeApp.state);
  }

  assert.deepEqual(states, ['ready', 'notInstalled', 'elsewhere']);
});

test('mock addToClaudeApp replies with nothing when ready, and fails as the app does otherwise or with claudeAppError', async () => {
  assert.deepEqual(await settingsBridge().request('addToClaudeApp'), {});
  await assert.rejects(settingsBridge('?mock&claudeApp=notInstalled').request('addToClaudeApp'), {
    code: 'claudeAppMissing',
    message: "The Claude app isn't installed.",
  });
  await assert.rejects(settingsBridge('?mock&claudeApp=elsewhere').request('addToClaudeApp'), {
    code: 'notInApplications',
    message: 'Move Heres to your Applications folder first: the Claude app runs Heres from there.',
  });
  await assert.rejects(setupBridge('?mock&claudeAppError').request('addToClaudeApp'), {
    code: 'openFailed',
    message: /^The Claude app couldn't open Heres' extension: .+\.$/,
  });
});

test('mock installGitTools turns missing git to installing, and the third setup after it answers found', async () => {
  const bridge = settingsBridge('?mock&git=missing');

  assert.deepEqual(await bridge.request('installGitTools'), {});
  const states = [];
  for (let index = 0; index < 4; index += 1) states.push(parseSetupReply(await bridge.request('setup')).git.state);

  assert.deepEqual(states, ['installing', 'installing', 'found', 'found']);
});

test('mock gitToolsError fails installGitTools with gitToolsFailed and leaves git missing', async () => {
  const bridge = settingsBridge('?mock&git=missing&gitToolsError');

  await assert.rejects(bridge.request('installGitTools'), { code: 'gitToolsFailed', message: /no install could be requested/ });
  assert.equal((await bridge.request('setup')).git.state, 'missing');
});

test('mock copyText on the Settings page replies with nothing and keeps the text as heres.lastCopied', async () => {
  const bridge = settingsBridge();

  assert.deepEqual(await bridge.request('copyText', { text: 'brew install git' }), {});
  assert.equal(globalThis.heres.lastCopied, 'brew install git');
});

test('mock setup.html has no default mode for a first launch or a mode choice, the reason first without it', async () => {
  const replies = [];
  for (const search of ['?mock', '?mock&reason=first', '?mock&reason=mode', '?mock&reason=mode&defaultMode=product']) {
    replies.push((await setupBridge(search).request('modes')).defaultMode);
  }

  assert.deepEqual(replies, [null, null, null, null]);
});

test('mock setup.html has Engineering as the default mode for missing git and the menu, or ?defaultMode\'s', async () => {
  const replies = [];
  for (const search of ['?mock&reason=git', '?mock&reason=menu', '?mock&reason=menu&defaultMode=product']) {
    replies.push((await setupBridge(search).request('modes')).defaultMode);
  }

  assert.deepEqual(replies, ['engineering', 'engineering', 'product']);
});

test('mock setup.html stores the chosen default mode', async () => {
  const bridge = setupBridge();

  assert.equal((await bridge.request('setDefaultMode', { mode: 'product' })).defaultMode, 'product');
  assert.equal((await bridge.request('modes')).defaultMode, 'product');
});

test('mock setup.html answers the setup kinds with Settings\' parameters', async () => {
  const bridge = setupBridge('?mock&git=missing&location=readOnly&claude=connected');

  const { git, location } = parseSetupReply(await bridge.request('setup'));

  assert.deepEqual([git.state, location, parseClaudeStatus(await bridge.request('claudeStatus')).state], ['missing', 'readOnly', 'connected']);
});

test('mock openFolder and closeSetup reply with nothing and keep their kind as heres.lastAction', async () => {
  const bridge = setupBridge();

  assert.deepEqual(await bridge.request('openFolder'), {});
  assert.equal(globalThis.heres.lastAction, 'openFolder');
  assert.deepEqual(await bridge.request('closeSetup'), {});
  assert.equal(globalThis.heres.lastAction, 'closeSetup');
});

test('the WebKit bridge posts the kind and params and resolves with the reply data', async () => {
  const posted = [];
  const postMessage = async (message) => {
    posted.push(message);
    return { ok: true, data: { name: 'repo' } };
  };
  globalThis.webkit = { messageHandlers: { heres: { postMessage } } };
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

  globalThis.heres.onEvent({ type: 'command', name: 'focusSearch' });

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

function previewEvents(bridge) {
  const events = [];
  bridge.onEvent((event) => {
    if (event.type === 'preview') events.push(event);
  });
  return events;
}

const after = (url) => ({ side: 'after', url, x: 0, y: 0, width: 400, height: 300, visible: true });
const before = (url) => ({ ...after(url), side: 'before' });

test('mock preview answers {}, then loads each frame at its URL\'s path, query and fragment', async () => {
  const bridge = mockBridge('?mock=website');
  const events = previewEvents(bridge);

  const reply = await bridge.request('preview', { frames: [before('heres-site://a.r/'), after('heres-site://b.r/plans.html?x=1#top')], siteWidth: 1280 });
  await new Promise((done) => setTimeout(done));

  assert.deepEqual([reply, events], [
    {},
    [
      { type: 'preview', side: 'before', state: 'loaded', address: '/', title: null, message: null, file: 'index.html', updatesItself: false },
      { type: 'preview', side: 'after', state: 'loaded', address: '/plans.html?x=1#top', title: null, message: null, file: 'plans.html', updatesItself: false },
    ],
  ]);
});

test('mock preview serves no file for a server\'s page', async () => {
  const bridge = mockBridge('?mock=nextsite');
  const loaded = nextEvent(bridge, 'preview');

  await bridge.request('preview', { frames: [after('http://localhost:3000/pricing?plan=cat')], siteWidth: 1280 });

  assert.deepEqual(await loaded, {
    type: 'preview', side: 'after', state: 'loaded', address: '/pricing?plan=cat', title: null, message: null, file: null, updatesItself: true,
  });
});

const mockServers = async (search) => parseServers(await mockBridge(search).request('servers'));

test('mock servers finds the nextsite set\'s server running and none for another set', async () => {
  assert.deepEqual(await mockServers('?mock=nextsite'), await mockServers('?mock=nextsite&server=running'));
  assert.deepEqual(await mockServers('?mock=website'), { servers: [], problem: null });
});

for (const [name, states] of [
  ['running', [['web', 'http://localhost:3000', 'running', '', true]]],
  ['none', [['web', 'http://localhost:3000', 'notRunning', null, null]]],
  ['otherWorktree', [['web', 'http://localhost:3000', 'otherWorktree', 'new-quote-form', null]]],
  ['elsewhere', [['web', 'http://localhost:3000', 'elsewhere', 'vet-directory', null]]],
  ['moved', [['web', 'http://localhost:3000', 'elsewhere', 'vet-directory', null], [null, 'http://localhost:3001', 'running', '', true]]],
]) {
  test(`mock server=${name} sets what the lookup finds, in any set`, async () => {
    const { servers, problem } = await mockServers(`?mock=website&server=${name}`);

    assert.deepEqual([servers.map((server) => [server.name, server.origin, server.state, server.place, server.html]), problem], [states, null]);
  });
}

test('mock server=problem names no server and says what launch.json has wrong', async () => {
  assert.deepEqual(await mockServers('?mock=nextsite&server=problem'), {
    servers: [], problem: '“web” in .claude/launch.json isn\'t on this Mac: https://staging.example.com',
  });
});

test('mock server=failed fails the lookup, and an unknown value names those expected', async () => {
  await assert.rejects(mockServers('?mock=nextsite&server=failed'), { code: 'serversFailed', message: 'The processes on this Mac couldn\'t be read.' });
  await assert.rejects(mockServers('?mock=nextsite&server=stopped'), {
    code: 'invalidRequest',
    message: 'Invalid server: expected running, none, otherWorktree, elsewhere, moved, problem, startable, starting, runFailed, missing, two or failed.',
  });
});

const servers = async (bridge) => parseServers(await bridge.request('servers')).servers;
const phases = async (bridge) => (await servers(bridge)).map(({ name, state, run }) => [name, state, run?.phase ?? null]);
const start = async (bridge, index = 0) => bridge.request('startServer', (await servers(bridge))[index].launch);

for (const [name, rows] of [
  ['startable', [['web', 'npm run dev', '', null]]],
  ['starting', [['web', 'npm run dev', '', 'starting']]],
  ['runFailed', [['web', 'npm run dev', '', 'failed']]],
  ['missing', [['web', 'npm run dev', '', null]]],
  ['two', [['web', 'npm run dev', '', null], ['api', 'PRICES=2026 node server.js', 'api', null]]],
]) {
  test(`mock server=${name} finds servers with commands, none of them running, however often it looks`, async () => {
    const bridge = mockBridge(`?mock=nextsite&server=${name}`);
    const found = async () => (await servers(bridge)).map(({ name: named, launch, run }) => [named, launch.command, launch.folder, run?.phase ?? null]);

    assert.deepEqual([await found(), await found(), await found()], [rows, rows, rows]);
  });
}

for (const name of ['startable', 'starting', 'runFailed']) {
  test(`mock startServer from server=${name} starts it, and it runs from the second lookup until stopServer`, async () => {
    const bridge = mockBridge(`?mock=nextsite&server=${name}`);

    assert.deepEqual(await start(bridge), { started: true });
    assert.deepEqual([await phases(bridge), await phases(bridge), await phases(bridge)], [
      [['web', 'notRunning', 'starting']], [['web', 'running', 'running']], [['web', 'running', 'running']],
    ]);
    const [{ run }] = await servers(bridge);
    assert.deepEqual(await bridge.request('stopServer', { id: run.id }), {});
    assert.deepEqual(await phases(bridge), [['web', 'notRunning', null]]);
  });
}

test('mock startServer starts one of two servers and leaves the other', async () => {
  const bridge = mockBridge('?mock=nextsite&server=two');

  await start(bridge, 1);

  assert.deepEqual([await phases(bridge), await phases(bridge)], [
    [['web', 'notRunning', null], ['api', 'notRunning', 'starting']],
    [['web', 'notRunning', null], ['api', 'running', 'running']],
  ]);
});

test('mock startServer fails for a program that isn\'t found, and for a command the lookup didn\'t show', async () => {
  const missing = mockBridge('?mock=nextsite&server=missing');
  const startable = mockBridge('?mock=nextsite&server=startable');

  await assert.rejects(start(missing), { code: 'programMissing', message: 'Heres didn\'t find npm in the folders your terminal looks for programs in.' });
  assert.deepEqual(await phases(missing), [['web', 'notRunning', null]]);
  await assert.rejects(startable.request('startServer', { entry: 0, command: 'npm start', folder: '' }), { code: 'launchChanged' });
});

test('mock startServer=<reply> sets the reply and starts nothing', async () => {
  const bridge = (reply) => mockBridge(`?mock=nextsite&server=startable&startServer=${reply}`);
  const cancelled = bridge('cancelled');

  assert.deepEqual([await start(cancelled), await phases(cancelled)], [{ started: false }, [['web', 'notRunning', null]]]);
  await assert.rejects(start(bridge('launchChanged')), { code: 'launchChanged', message: /^\.claude\/launch\.json changed since / });
  await assert.rejects(start(bridge('portTaken')), { code: 'portTaken', message: /^Port 3000 is taken, / });
  await assert.rejects(start(bridge('missing')), {
    code: 'invalidRequest', message: 'Invalid startServer: expected cancelled, launchChanged or portTaken.',
  });
});

test('mock preview names the file in the site\'s folder its URL\'s host names', async () => {
  const bridge = mockBridge('?mock=website');
  const loaded = nextEvent(bridge, 'preview');

  await bridge.request('preview', { frames: [after('heres-site://w1.r646f6373/guide/')], siteWidth: 1280 });

  assert.equal((await loaded).file, 'docs/guide/index.html');
});

const heading = (quote) => ({
  quote,
  rect: { x: 40, y: 40, width: 600, height: 60 },
  element: { tag: 'h1', index: 0, id: null, classes: null, path: 'body > h1:nth-of-type(1)', html: `<h1>${quote}</h1>` },
});

test('mock pin mode pins After\'s first h1, as its version has it', async () => {
  const bridge = mockBridge('?mock=website');
  await bridge.request('preview', { frames: [after(`heres-site://${heroText.hash}.r/`)], siteWidth: 1280 });
  const pinned = nextEvent(bridge, 'previewMark');

  assert.deepEqual(await bridge.request('previewPinMode', { on: true }), {});
  assert.deepEqual(await pinned, { type: 'previewMark', side: 'after', kind: 'pin', ...heading('Care for every paw, at every age') });
});

test('mock previewSelection selects its text in its side\'s first h1 once the side loads', async () => {
  const bridge = mockBridge('?mock=website&previewSelection=before:Pet insurance: cover');
  const selected = nextEvent(bridge, 'previewMark');

  await bridge.request('preview', { frames: [before(`heres-site://${heroText.parents[0]}.r/`), after(`heres-site://${heroText.hash}.r/`)], siteWidth: 1280 });

  assert.deepEqual(await selected, {
    type: 'previewMark',
    side: 'before',
    kind: 'selection',
    ...heading('Pet insurance that keeps up with your pets'),
    quote: 'Pet insurance: cover',
  });
});

test('mock previewPins finds every pin, 100 px apart in order, or with pinsMissing none', async () => {
  const pins = [{ key: 3, number: 1, quote: 'Care', current: false }, { key: null, number: null, quote: 'Paw', current: true }];
  const reported = async (search) => {
    const bridge = mockBridge(search);
    const event = nextEvent(bridge, 'previewMark');
    assert.deepEqual(await bridge.request('previewPins', { side: 'before', pins }), {});
    return event;
  };

  assert.deepEqual([await reported('?mock=website'), await reported('?mock=website&pinsMissing')], [
    { type: 'previewMark', side: 'before', kind: 'pins', pins: [{ key: 3, found: true, top: 100 }, { key: null, found: true, top: 200 }] },
    { type: 'previewMark', side: 'before', kind: 'pins', pins: [{ key: 3, found: false, top: 100 }, { key: null, found: false, top: 200 }] },
  ]);
});

test('mock preview loads a side again only when its URL changes, or after it closed', async () => {
  const bridge = mockBridge('?mock=website');
  const events = previewEvents(bridge);
  const tick = () => new Promise((done) => setTimeout(done));

  await bridge.request('preview', { frames: [after('heres-site://b.r/')], siteWidth: 1280 });
  await tick();
  await bridge.request('preview', { frames: [{ ...after('heres-site://b.r/'), width: 200 }], siteWidth: 390 });
  await tick();
  await bridge.request('preview', { frames: [], siteWidth: 1280 });
  await bridge.request('preview', { frames: [after('heres-site://b.r/')], siteWidth: 1280 });
  await tick();

  assert.equal(events.length, 2);
});

for (const [name, events] of [
  ['before:failed', [['before', 'failed', null, "The page couldn't load"], ['after', 'loaded', '/', null]]],
  ['after:stopped', [['before', 'loaded', '/', null], ['after', 'stopped', null, null]]],
]) {
  test(`mock previewState=${name} reaches that state on its side, and loads the other`, async () => {
    const bridge = mockBridge(`?mock=website&previewState=${name}`);
    const sent = previewEvents(bridge);

    await bridge.request('preview', { frames: [before('heres-site://a.r/'), after('heres-site://b.r/')], siteWidth: 1280 });
    await new Promise((done) => setTimeout(done));

    assert.deepEqual(sent.map(({ side, state, address, message }) => [side, state, address, message]), events);
  });
}

test('mock previewState fails preview with invalidRequest for a state other than failed or stopped', async () => {
  await assert.rejects(mockBridge('?mock=website&previewState=after:loaded').request('preview', { frames: [], siteWidth: 1280 }), {
    code: 'invalidRequest',
    message: 'Invalid previewState: expected <side>:failed or stopped.',
  });
});

test('mock takeSitePicture holds the last page taken, without its fragment, until keepSitePicture keeps it', async () => {
  const bridge = mockBridge('?mock=nextsite');
  const take = (address) => bridge.request('takeSitePicture', { hash: 'a'.repeat(40), origin: 'http://localhost:3000', address });
  const first = await take('/');
  const second = await take('/pricing#dogs');

  assert.equal(second.address, '/pricing');
  await assert.rejects(bridge.request('keepSitePicture', { id: first.id }), { code: 'pictureGone' });
  assert.deepEqual(await bridge.request('keepSitePicture', { id: second.id }), {});
  await assert.rejects(bridge.request('keepSitePicture', { id: second.id }), { code: 'pictureGone' });
});

const nextsiteHashes = parseLog(recorded(loadFixtures('nextsite'), 'log', { scope: 'all' })).commits.map(({ hash }) => hash);
const picturedAddresses = async (search) => {
  const bridge = mockBridge(search);
  const replies = await Promise.all(nextsiteHashes.map((hash) => bridge.request('sitePictures', { hash })));
  return replies.map((reply) => parsePictures(reply).map(({ address }) => address));
};

for (const [search, expected] of [
  ['?mock=nextsite', [['/', '/pricing'], ['/', '/about', '/pricing'], ['/', '/pricing']]],
  ['?mock=nextsite&pictures=none', [[], [], []]],
  ['?mock=nextsite&pictures=failed', [['/'], ['/', '/about', '/pricing'], ['/', '/pricing']]],
  ['?mock=website', [[], [], []]],
]) {
  test(`mock sitePictures of ${search} gives each version's pictures, newest first`, async () => {
    assert.deepEqual(await picturedAddresses(search), expected);
  });
}

test('mock pictures=failed fails every page taken, with a reason', async () => {
  const take = mockBridge('?mock=nextsite&pictures=failed').request('takeSitePicture', {
    hash: nextsiteHashes[0], origin: 'http://localhost:3000', address: '/pricing',
  });

  await assert.rejects(take, { code: 'pictureFailed', message: 'The page took over 30 seconds to load.' });
});

test('mock pictures with an unknown value names those expected', async () => {
  await assert.rejects(picturedAddresses('?mock=nextsite&pictures=some'), {
    code: 'invalidRequest', message: 'Invalid pictures: expected none or failed.',
  });
});

test('mock preview shows a version\'s picture at its address, from no file', async () => {
  const bridge = mockBridge('?mock=nextsite');
  const loaded = nextEvent(bridge, 'preview');

  await bridge.request('preview', { frames: [after(`heres-picture://${nextsiteHashes[0]}/pricing?plan=cat`)], siteWidth: 1280 });

  assert.deepEqual(await loaded, {
    type: 'preview', side: 'after', state: 'loaded', address: '/pricing?plan=cat', title: null, message: null, file: null, updatesItself: false,
  });
});

test('mock previewCommand answers {}', async () => {
  assert.deepEqual(await mockBridge('?mock=website').request('previewCommand', { command: 'back' }), {});
});

test('mock chooseSiteFolder answers siteFolder\'s path, else null as a cancel', async () => {
  assert.deepEqual(
    [await mockBridge('?mock=website&siteFolder=docs').request('chooseSiteFolder'), await mockBridge('?mock=website').request('chooseSiteFolder')],
    [{ path: 'docs' }, { path: null }],
  );
});

test('mock keptVersions says the repository keeps versions, without a failure', async () => {
  assert.deepEqual(await mockBridge('?mock=website').request('keptVersions'), { on: true, folder: false, failure: null });
});

test('mock versions replies with the set\'s recorded versions', async () => {
  assert.deepEqual(await mockBridge('?mock=website').request('versions'), recorded(website, 'versions'));
});

test('mock keptVersions=off keeps no versions, so versions replies with none', async () => {
  const bridge = mockBridge('?mock=website&keptVersions=off');

  assert.deepEqual([(await bridge.request('keptVersions')).on, await bridge.request('versions')], [false, { versions: '' }]);
});

test('mock keptVersionsFailure replies with git\'s message as the failure', async () => {
  const { failure } = await mockBridge('?mock=website&keptVersionsFailure').request('keptVersions');

  assert.match(failure, /^error: insufficient permission for adding an object to repository database/);
});

test('mock setKeptVersions on keeps versions, replies with the state, then sends keptVersionsChanged', async () => {
  const bridge = mockBridge('?mock=website&keptVersions=off');
  const changed = nextEvent(bridge, 'keptVersionsChanged');

  const reply = await bridge.request('setKeptVersions', { on: true });
  await changed;

  assert.deepEqual([reply, (await bridge.request('keptVersions')).on, await bridge.request('versions')], [{ on: true }, true, recorded(website, 'versions')]);
});

test('mock setKeptVersions off stops keeping versions and deletes them', async () => {
  const bridge = mockBridge('?mock=website');
  const changed = nextEvent(bridge, 'keptVersionsChanged');

  const reply = await bridge.request('setKeptVersions', { on: false });
  await changed;

  assert.deepEqual([reply, await bridge.request('versions')], [{ on: false }, { versions: '' }]);
});

const folder = loadFixtures('folder');

test('mock folder serves a folder\'s history: its repoInfo, refs, versions and unsaved changes', async () => {
  const bridge = mockBridge('?mock=folder');
  const kinds = ['repoInfo', 'refs', 'versions', 'uncommitted'];

  assert.deepEqual(await Promise.all(kinds.map((kind) => bridge.request(kind))), kinds.map((kind) => recorded(folder, kind)));
  assert.deepEqual((await bridge.request('repoInfo')).history, 'heres');
});

test('the folder set records no log, which the page doesn\'t request for a history', async () => {
  assert.equal(folder.requests.some((request) => request.kind === 'log'), false);
  await assert.rejects(mockBridge('?mock=folder').request('log', { scope: 'all' }), { code: 'notRecorded' });
});

test('mock keptVersions in a folder\'s history keeps versions as a folder, whatever keptVersions=off says', async () => {
  const bridge = mockBridge('?mock=folder&keptVersions=off');

  assert.deepEqual(
    [await bridge.request('keptVersions'), await bridge.request('versions')],
    [{ on: true, folder: true, failure: null }, recorded(folder, 'versions')],
  );
});

test('mock keptVersionsFailure in a folder\'s history replies with git\'s message as the failure', async () => {
  const { failure } = await mockBridge('?mock=folder&keptVersionsFailure').request('keptVersions');

  assert.match(failure, /^error: insufficient permission/);
});

const app = loadFixtures('app');
const keptOn = recorded(app, 'versionNoteMarks').marks[0].commit;
const keptImage = recorded(app, 'versionNotes', { commit: keptOn }).sets[0];
const keptImageParams = { commit: keptOn, set: keptImage.id, name: keptImage.notes[0].image.name };

test('mock version notes replay the recorded marks, sets and images', async () => {
  const bridge = mockBridge('?mock=app');

  assert.deepEqual(await bridge.request('versionNoteMarks', {}), recorded(app, 'versionNoteMarks'));
  assert.deepEqual(await bridge.request('versionNotes', { commit: keptOn }), recorded(app, 'versionNotes', { commit: keptOn }));
  assert.deepEqual(await bridge.request('versionNoteImage', keptImageParams), recorded(app, 'versionNoteImage', keptImageParams));
});

test('mock version notes of a set without recorded ones answer no marks, no sets and a gone image', async () => {
  const bridge = mockBridge();
  const params = { commit: commits[0].hash, set: keptImage.id, name: `${keptImage.id}-1.png` };

  assert.deepEqual(await bridge.request('versionNoteMarks', {}), { marks: [] });
  assert.deepEqual(await bridge.request('versionNotes', { commit: commits[0].hash }), { sets: [] });
  await assert.rejects(bridge.request('versionNoteImage', params), (error) => {
    assert.equal(error.code, 'imageGone');
    assert.match(error.message, new RegExp(`^The picture is gone: .*/${params.name} was deleted\\.$`));
    return true;
  });
});

test('mock versionNoteImageError fails every recorded image with imageGone, and leaves marks and sets as recorded', async () => {
  const bridge = mockBridge('?mock=app&versionNoteImageError');

  await assert.rejects(bridge.request('versionNoteImage', keptImageParams), { code: 'imageGone' });
  assert.deepEqual(await bridge.request('versionNoteMarks', {}), recorded(app, 'versionNoteMarks'));
});
