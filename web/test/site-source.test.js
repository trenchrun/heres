import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  NO_PAGE,
  choicePrefs,
  isLive,
  lookupDelay,
  packagePath,
  parsePackage,
  parseServers,
  pickServer,
  projectFolder,
  pageAfter,
  reloadsPage,
  serverKey,
  siteChoice,
  siteSource,
  siteState,
} from '../js/site-source.js';
import { pictureSides } from '../js/site-pictures.js';
import { parseLog } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const automatic = { kind: 'automatic' };
const server = (fields = {}) => ({
  name: 'web', origin: 'http://localhost:3000', state: 'running', place: '', html: true, instance: '41:1700000000000000', launch: null, run: null, ...fields,
});
const launch = { entry: 0, command: 'npm run dev', folder: '' };
const run = { id: 'R1', phase: 'running', output: 'ready\n', reason: null };
const reply = (fields) => ({ servers: [server(fields)], problem: null });

test('parseServers reads named and found servers, with null for what isn\'t known', () => {
  const servers = [
    server(),
    server({ state: 'notRunning', place: null, html: null, instance: null }),
    server({ name: null, origin: 'https://[::1]:8443', place: 'apps/site' }),
    server({ launch }),
    server({ launch: { ...launch, entry: 2, folder: 'apps/site' }, run }),
    server({ state: 'notRunning', run: { ...run, phase: 'starting', output: '' } }),
    server({ state: 'notRunning', launch, run: { ...run, phase: 'failed', reason: 'It ended with exit code 1' } }),
  ];

  assert.deepEqual(parseServers({ servers, problem: '.claude/launch.json isn\'t a JSON object.' }), {
    servers,
    problem: '.claude/launch.json isn\'t a JSON object.',
  });
  assert.deepEqual(parseServers({ servers: [], problem: null }), { servers: [], problem: null });
});

for (const [name, value, message] of [
  ['a reply without a list', { problem: null }, /^parseServers: expected a list of servers, got undefined$/],
  ['a server that isn\'t an object', { servers: [null], problem: null }, /^parseServers: expected a server object, got null$/],
  ['a name that isn\'t text', reply({ name: 4 }), /^parseServers: expected a name that is text or null, got 4$/],
  ['an origin with a path', reply({ origin: 'http://localhost:3000/a' }), /^parseServers: expected an http or https origin, got "http:\/\/localhost:3000\/a"$/],
  ['an origin of another scheme', reply({ origin: 'heres-site://w0.r' }), /^parseServers: expected an http or https origin, got /],
  ['an unknown state', reply({ state: 'stopped' }), /^parseServers: expected a state of running, notRunning, otherWorktree or elsewhere, got "stopped"$/],
  ['a missing place', reply({ place: undefined }), /^parseServers: expected a place that is text or null, got undefined$/],
  ['an html that isn\'t a boolean', reply({ html: 'yes' }), /^parseServers: expected an html that is true, false or null, got "yes"$/],
  ['an instance that isn\'t text', reply({ instance: 41 }), /^parseServers: expected an instance that is text or null, got 41$/],
  ['a missing launch', reply({ launch: undefined }), /^parseServers: expected a launch that is an object or null, got undefined$/],
  ['a launch that isn\'t an object', reply({ launch: 'npm run dev' }), /^parseServers: expected a launch that is an object or null, got "npm run dev"$/],
  ['a launch whose entry isn\'t a place in the file', reply({ launch: { ...launch, entry: -1 } }), /^parseServers: expected a launch entry from 0, got -1$/],
  ['a launch without a command', reply({ launch: { ...launch, command: '' } }), /^parseServers: expected a launch command that is text, got ""$/],
  ['a launch whose folder isn\'t text', reply({ launch: { ...launch, folder: null } }), /^parseServers: expected a launch folder that is text, got null$/],
  ['a missing run', reply({ run: undefined }), /^parseServers: expected a run that is an object or null, got undefined$/],
  ['a run without an id', reply({ run: { ...run, id: '' } }), /^parseServers: expected a run id that is text, got ""$/],
  ['an unknown phase', reply({ run: { ...run, phase: 'stopped' } }), /^parseServers: expected a run phase of starting, running or failed, got "stopped"$/],
  ['a run whose output isn\'t text', reply({ run: { ...run, output: null } }), /^parseServers: expected a run output that is text, got null$/],
  ['a run whose reason isn\'t text', reply({ run: { ...run, reason: 1 } }), /^parseServers: expected a run reason that is text or null, got 1$/],
  ['a problem that isn\'t text', { servers: [], problem: false }, /^parseServers: expected a problem that is text or null, got false$/],
]) {
  test(`parseServers refuses ${name}`, () => {
    assert.throws(() => parseServers(value), (error) => message.test(error.message));
  });
}

for (const [origin, key] of [
  ['http://localhost:5173', 'port:5173'],
  ['http://[::1]:4321', 'port:4321'],
  ['http://localhost', 'port:80'],
  ['https://app.localhost', 'port:443'],
]) {
  test(`an unnamed server at ${origin} is known by ${key}`, () => {
    assert.equal(serverKey(server({ name: null, origin })), key);
  });
}

test('a named server is known by its name, whatever its port', () => {
  assert.equal(serverKey(server({ name: 'my site: web' })), 'name:my site: web');
});

for (const [siteRoot, siteServer, choice] of [
  [null, null, automatic],
  [undefined, undefined, automatic],
  ['', null, { kind: 'folder', folder: '' }],
  ['docs', null, { kind: 'folder', folder: 'docs' }],
  ['../docs', null, automatic],
  [null, 'name:web', { kind: 'server', key: 'name:web' }],
  [null, 'port:5173', { kind: 'server', key: 'port:5173' }],
  [null, 'name:', automatic],
  [null, 'port:0', automatic],
  [null, 'port:65536', automatic],
  [null, 'port:3000/a', automatic],
  [null, 'web', automatic],
  [null, 3000, automatic],
  // an older version of Heres sets the folder and leaves the server
  ['docs', 'name:web', { kind: 'folder', folder: 'docs' }],
]) {
  test(`the stored folder ${JSON.stringify(siteRoot)} and server ${JSON.stringify(siteServer)} read as ${JSON.stringify(choice)}`, () => {
    assert.deepEqual(siteChoice({ siteRoot, siteServer }), choice);
  });
}

test('a choice is stored as a folder or a server, clearing the other, and Automatic clears both', () => {
  assert.deepEqual(choicePrefs({ kind: 'folder', folder: '' }), { siteRoot: '', siteServer: null });
  assert.deepEqual(choicePrefs({ kind: 'server', key: 'name:web' }), { siteRoot: null, siteServer: 'name:web' });
  assert.deepEqual(choicePrefs(automatic), { siteRoot: null, siteServer: null });
});

test('a site\'s package.json is in its folder, and at the top level for public or without a site', () => {
  assert.deepEqual(['', 'docs', 'public', 'web/app', null].map(packagePath), [
    'package.json', 'docs/package.json', 'package.json', 'web/app/package.json', 'package.json',
  ]);
});

test('a site\'s project is in its folder, and at the top level for public or without a site', () => {
  assert.deepEqual(['', 'docs', 'public', null].map(projectFolder), ['', 'docs', '', '']);
});

for (const [name, content, expected] of [
  ['a dev script', { scripts: { dev: 'vite' } }, { built: true, framework: null }],
  ['a build script', { scripts: { build: 'make' } }, { built: true, framework: null }],
  ['only other scripts, or empty ones', { scripts: { test: 'node --test', dev: '', build: ' ' } }, { built: false, framework: null }],
  ['scripts of another shape', { scripts: ['dev'], dependencies: 'next' }, { built: false, framework: null }],
  ['Next.js', { scripts: { dev: 'next dev' }, dependencies: { react: '19', next: '16' } }, { built: true, framework: 'next' }],
  ['Nuxt', { devDependencies: { nuxt: '4' } }, { built: false, framework: 'nuxt' }],
  ['Astro', { dependencies: { astro: '6' } }, { built: false, framework: 'astro' }],
  ['SvelteKit', { devDependencies: { '@sveltejs/kit': '2' } }, { built: false, framework: 'sveltekit' }],
  ['Next.js beside Astro', { dependencies: { astro: '6' }, devDependencies: { next: '16' } }, { built: false, framework: 'next' }],
]) {
  test(`parsePackage reads ${name}`, () => {
    assert.deepEqual(parsePackage(JSON.stringify(content)), expected);
  });
}

test('parsePackage reads text that isn\'t a JSON object as not built, with no framework', () => {
  for (const text of ['', '{ "scripts": { "dev":', '[]', 'null', '"next"']) assert.deepEqual(parsePackage(text), { built: false, framework: null });
});

const notRunning = [server({ state: 'notRunning', place: null, html: null, instance: null })];

for (const [name, fields, source] of [
  ['a plain site with a server running', { root: '', built: false, servers: [server()] }, 'files'],
  ['a Vite project, with its index.html and a dev script', { root: '', built: true, servers: [server()] }, 'server'],
  ['a Vite project before its server is looked up', { root: '', built: true, servers: null }, 'server'],
  ['a built project without an index.html', { root: null, built: true, servers: [] }, 'server'],
  ['a server that isn\'t running, without an index.html or a script', { root: null, built: false, servers: notRunning }, 'server'],
  ['neither an index.html, a script nor a server', { root: null, built: false, servers: [] }, 'none'],
  ['neither an index.html nor a script, before a lookup', { root: null, built: false, servers: null }, 'none'],
  ['a chosen folder of a built project', { choice: { kind: 'folder', folder: 'docs' }, root: 'docs', built: true, servers: [server()] }, 'files'],
  ['a chosen server beside a plain site', { choice: { kind: 'server', key: 'name:web' }, root: '', built: false, servers: [server()] }, 'server'],
]) {
  test(`${name}: the site shows from ${source}`, () => {
    assert.equal(siteSource({ choice: automatic, ...fields }), source);
  });
}

test('a docs site beside a top-level package.json with a build script shows from its files', () => {
  const files = new Map([['docs/index.html', '<h1>Docs</h1>'], ['package.json', '{"scripts":{"build":"tsc"}}']]);
  const { built } = parsePackage(files.get(packagePath('docs')) ?? '');

  assert.equal(siteSource({ choice: automatic, root: 'docs', built, servers: [server()] }), 'files');
});

test('the nextsite set shows from its server at every version and in the working tree', () => {
  const nextsite = loadFixtures('nextsite');
  const { commits } = parseLog(recorded(nextsite, 'log', { scope: 'all' }));
  const text = (params) => Buffer.from(recorded(nextsite, 'content', { ...params, path: 'package.json' }).content, 'base64').toString();

  for (const params of [{}, ...commits.map(({ hash }) => ({ hash }))]) {
    assert.deepEqual(parsePackage(text(params)), { built: true, framework: 'next' });
  }
});

const found = (port, fields = {}) => server({ name: null, origin: `http://localhost:${port}`, ...fields });
const named = (name, fields = {}) => server({ name, ...fields });

for (const [name, servers, choice, expected] of [
  ['the first named server that answered HTML', [named('api', { html: false }), named('web'), named('docs'), found(4000)], automatic, 'name:web'],
  ['a found server that answered HTML over a named one that didn\'t', [named('api', { html: false }), found(4000), found(5000)], automatic, 'port:4000'],
  ['a server that answered HTML over one without an answer yet', [named('web', { html: null }), found(4000)], automatic, 'port:4000'],
  ['the first without an answer yet over one whose answer isn\'t HTML', [named('api', { html: false }), named('web', { html: null })], automatic, 'name:web'],
  ['a named server whose answer isn\'t HTML, alone', [named('api', { html: false }), named('jobs', { html: false })], automatic, 'name:api'],
  ['the chosen server while it runs', [named('web'), named('api', { html: false })], { kind: 'server', key: 'name:api' }, 'name:api'],
  ['the chosen server in another folder', [named('web', { state: 'elsewhere' }), found(4000)], { kind: 'server', key: 'name:web' }, 'name:web'],
  [
    'another one when the chosen server moved to another port',
    [named('web', { state: 'notRunning', html: null }), found(3001)],
    { kind: 'server', key: 'name:web' },
    'port:3001',
  ],
  [
    'another one when the chosen server is another worktree\'s',
    [named('web', { state: 'otherWorktree' }), found(3001)],
    { kind: 'server', key: 'name:web' },
    'port:3001',
  ],
  ['another one when the chosen server is gone', [named('web')], { kind: 'server', key: 'port:4000' }, 'name:web'],
]) {
  test(`pickServer takes ${name}`, () => {
    assert.equal(serverKey(pickServer(servers, choice)), expected);
  });
}

test('pickServer takes nothing while no server runs here, one in another folder or worktree included', () => {
  const servers = ['notRunning', 'elsewhere', 'otherWorktree'].map((state) => named(state, { state }));

  assert.equal(pickServer(servers, automatic), null);
  assert.equal(pickServer(servers, { kind: 'server', key: 'name:otherWorktree' }), null);
  assert.equal(pickServer([], automatic), null);
});

const looked = (servers) => ({ servers, problem: null });

for (const [name, fields, expected] of [
  ['a plain site\'s files, while its servers are looked up', { root: '', lookup: null }, { state: 'files' }],
  ['a plain site\'s files at an older version', { root: '', live: false }, { state: 'files' }],
  ['a plain site\'s files when the lookup failed', { root: '', lookup: { error: 'No reply.' } }, { state: 'files' }],
  ['no site in a chosen folder without one', { choice: { kind: 'folder', folder: 'docs' }, built: true }, { state: 'noSite' }],
  ['the lookup of a built site', { built: true, lookup: null }, { state: 'findingServer' }],
  ['a built site\'s server', { built: true }, { state: 'server', server: server() }],
  ['that a server can\'t show an older version, before any lookup', { built: true, live: false, lookup: null }, { state: 'notLive' }],
  ['that no server runs', { built: true, lookup: looked(notRunning) }, { state: 'noServer' }],
  ['the lookup\'s failure for a built site', { built: true, lookup: { error: 'No reply.' } }, { state: 'error', message: 'No reply.' }],
  ['the lookup before saying there is no site', { lookup: null }, { state: 'findingServer' }],
  ['no site when nothing builds one and no server is known', { lookup: looked([]) }, { state: 'noSite' }],
  ['the server found where nothing else tells of a site', {}, { state: 'server', server: server() }],
  ['that the server found can\'t show an older version', { live: false }, { state: 'notLive' }],
]) {
  test(`the view shows ${name}`, () => {
    assert.deepEqual(siteState({ choice: automatic, root: null, built: false, lookup: looked([server()]), live: true, ...fields }), expected);
  });
}

const kept = [{ address: '/', takenAt: 1_700_000_000, cut: [] }];
const compared = { before: { hash: 'aaaa' }, after: { hash: 'bbbb' } };
const picturesOf = (fields) => pictureSides({ live: false, sides: compared, before: [], after: [], ...fields });
const both = { state: 'pictures', pictures: { before: { pictures: 'aaaa' }, after: { pictures: 'bbbb' } } };
const web = { state: 'server', server: server() };

for (const [name, fields, pictures, expected] of [
  ['the live page of the newest version with pictures', {}, { before: kept, after: kept }, web],
  ['the live page while only the earlier version has pictures', {}, { before: kept }, web],
  ['an older version\'s pictures', { live: false }, { before: kept, after: kept }, both],
  ['an older version\'s pictures alone', { live: false }, { after: kept },
    { state: 'pictures', pictures: { before: null, after: { pictures: 'bbbb' } } }],
  ['the newest version\'s pictures while no server runs', { lookup: looked(notRunning) }, { before: kept, after: kept }, both],
  ['pictures while the servers are looked up', { lookup: null }, { before: kept, after: kept }, both],
  ['pictures when the lookup failed', { lookup: { error: 'No reply.' } }, { before: kept, after: kept }, both],
  ['pictures where only a server that stopped told of a site', { built: false, lookup: looked([]) }, { before: kept, after: kept }, both],
  ['that an older version without pictures can\'t show', { live: false }, { before: kept }, { state: 'notLive' }],
  ['that no server runs for a version without pictures', { lookup: looked(notRunning) }, { before: kept }, { state: 'noServer' }],
  ['that no server runs for the working tree', { lookup: looked(notRunning) },
    { sides: { ...compared, after: { hash: null } }, before: kept }, { state: 'noServer' }],
  ['the lookup of a version without pictures', { lookup: null }, { before: kept }, { state: 'findingServer' }],
  ['the lookup\'s failure for a version without pictures', { lookup: { error: 'No reply.' } }, { before: kept }, { state: 'error', message: 'No reply.' }],
  ['that an older version can\'t show with Version pictures off', { live: false }, {}, { state: 'notLive' }],
  ['a plain site\'s files, never pictures', { root: '', built: false, live: false }, { before: kept, after: kept }, { state: 'files' }],
  ['a chosen folder\'s files, never pictures', { choice: { kind: 'folder', folder: 'docs' }, root: 'docs', live: false }, { before: kept, after: kept },
    { state: 'files' }],
  ['no site in a chosen folder without one, never pictures', { choice: { kind: 'folder', folder: 'docs' }, live: false }, { before: kept, after: kept },
    { state: 'noSite' }],
]) {
  test(`with pictures kept, the view shows ${name}`, () => {
    const site = { choice: automatic, root: null, built: true, lookup: looked([server()]), live: true, ...fields };

    assert.deepEqual(siteState({ ...site, pictures: picturesOf(pictures) }), expected);
  });
}

const head = '3f786850e387550fdab836ed7e6dc881de23001e';
const parent = 'a94a8fe5ccb19ba61c4c0873d391e987982fbbd3';

for (const [name, shown, unchanged, live] of [
  ['the uncommitted changes', { view: 'uncommitted', base: head }, false, true],
  ['a range to the working tree', { view: 'range', base: parent, head: null }, false, true],
  ['a range to the newest version', { view: 'range', base: parent, head }, true, false],
  ['the newest version with nothing changed since', { view: 'commit', commit: head, parent }, true, true],
  ['the newest version with changes since', { view: 'commit', commit: head, parent }, false, false],
  ['an older version', { view: 'commit', commit: parent, parent: 'empty' }, true, false],
]) {
  test(`a server ${live ? 'shows' : 'can\'t show'} ${name}`, () => {
    assert.equal(isLive(shown, { newest: head, unchanged }), live);
  });
}

test('isLive refuses a view it does not know', () => {
  assert.throws(
    () => isLive({ view: 'notes' }, { newest: head, unchanged: true }),
    /^Error: isLive: expected a view of commit, uncommitted or range, got "notes"$/,
  );
});

const start = 1_700_000_000_000;
const load = { started: start + 900, finished: start + 1_400 };

for (const [name, fields, reloads] of [
  ['a file changed after the load', { changedAt: start + 5_000, lastActivity: 1_700_000_005 }, true],
  ['a page that updates itself', { updatesItself: true, changedAt: start + 5_000, lastActivity: 1_700_000_005 }, false],
  ['an ignored file, with the last activity before the load', { changedAt: start + 5_000, lastActivity: 1_699_999_999 }, false],
  ['an ignored file, with no activity known', { changedAt: start + 5_000, lastActivity: null }, false],
  ['an activity in the second the load started', { changedAt: start + 5_000, lastActivity: 1_700_000_000 }, true],
  ['a change within a second of the load', { changedAt: start + 2_400, lastActivity: 1_700_000_002 }, false],
  ['a change just over a second after the load', { changedAt: start + 2_401, lastActivity: 1_700_000_002 }, true],
  ['a change during the load', { changedAt: start + 1_000, lastActivity: 1_700_000_001 }, false],
  ['a page still loading', { changedAt: start + 5_000, lastActivity: 1_700_000_005, load: { started: start, finished: null } }, false],
]) {
  test(`${name} ${reloads ? 'reloads' : 'doesn\'t reload'} the page`, () => {
    assert.equal(reloadsPage({ updatesItself: false, load, ...fields }), reloads);
  });
}

const loading = { state: 'loading', updatesItself: false };
const loaded = { state: 'loaded', updatesItself: false };

test('a page\'s load runs from its loading event to its loaded one', () => {
  const started = pageAfter(NO_PAGE, loading, start);
  assert.deepEqual(started, { updatesItself: false, load: { started: start, finished: null } });
  assert.deepEqual(pageAfter(started, { ...loaded, updatesItself: true }, start + 400), {
    updatesItself: true,
    load: { started: start, finished: start + 400 },
  });
});

test('a load asked for again while it runs keeps its start', () => {
  const started = pageAfter(NO_PAGE, loading, start);
  assert.deepEqual(pageAfter(started, loading, start + 50), started);
});

test('a new address in the same page is no load', () => {
  const page = { updatesItself: false, load };
  assert.deepEqual(pageAfter(page, loaded, start + 9_000), page);
});

for (const state of ['failed', 'stopped']) {
  test(`a page that ${state} has finished loading and doesn't update itself, so a change reloads it`, () => {
    const page = pageAfter({ updatesItself: true, load: { started: start, finished: null } }, { state, updatesItself: false }, start + 300);
    assert.deepEqual(page, { updatesItself: false, load: { started: start, finished: start + 300 } });
    assert.equal(reloadsPage({ ...page, changedAt: start + 5_000, lastActivity: 1_700_000_005 }), true);
  });
}

for (const [name, servers, waits, delay] of [
  ['half a second while one starts', [server(), server({ state: 'notRunning', launch, run: { ...run, phase: 'starting' } })], true, 500],
  ['two seconds while the view waits for one', [server({ state: 'notRunning', launch, run: { ...run, phase: 'failed' } })], true, 2000],
  ['never while the view waits for none', [server({ launch, run })], false, null],
]) {
  test(`the servers are looked up again after ${name}`, () => {
    assert.equal(lookupDelay({ servers, waits }), delay);
  });
}
