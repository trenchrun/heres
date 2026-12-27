/** Decisions for a site that runs from a server: files or server, which server, whether it runs what's shown, and when to reload its page. */

/** @typedef {{ name: string|null, origin: string, state: 'running'|'notRunning'|'otherWorktree'|'elsewhere', place: string|null,
             html: boolean|null, instance: string|null, launch: Launch|null, run: Run|null }} Server */
/** @typedef {{ entry: number, command: string, folder: string }} Launch   an entry's place in launch.json, and its folder from the worktree's */
/** @typedef {{ id: string, phase: 'starting'|'running'|'failed', output: string, reason: string|null }} Run   a server Heres started */
/** @typedef {{ kind: 'automatic' } | { kind: 'folder', folder: string } | { kind: 'server', key: string }} Choice   key: `serverKey`'s */
/** @typedef {'next'|'nuxt'|'astro'|'sveltekit'} Framework */

const STATES = new Set(['running', 'notRunning', 'otherWorktree', 'elsewhere']);
const PHASES = new Set(['starting', 'running', 'failed']);
const ORIGIN = /^https?:\/\/[^/?#]+$/;
const DEFAULT_PORTS = { 'http:': '80', 'https:': '443' };
const MAX_PORT = 65_535;
// each framework's npm package, in the order they are looked for
const FRAMEWORKS = [['next', 'next'], ['nuxt', 'nuxt'], ['astro', 'astro'], ['@sveltejs/kit', 'sveltekit']];
const SETTLE_MS = 1000;
const STARTING_MS = 500;
const WAITING_MS = 2000;

/** @typedef {{ updatesItself: boolean, load: { started: number|null, finished: number|null } }} Page   its last load's times in ms */

/** A server's page before its first load. */
export const NO_PAGE = { updatesItself: false, load: { started: null, finished: null } };

/** Reads a `servers` reply; throws naming what was expected. */
export function parseServers({ servers, problem }) {
  if (!Array.isArray(servers)) throw malformed('a list of servers', servers);
  if (!isTextOrNull(problem)) throw malformed('a problem that is text or null', problem);
  return { servers: servers.map(parseServer), problem };
}

/** What a server is chosen by: `name:<name>`, or `port:<port>` for an unnamed one. */
export function serverKey({ name, origin }) {
  if (name !== null) return `name:${name}`;
  const { port, protocol } = new URL(origin);
  return `port:${port || DEFAULT_PORTS[protocol]}`;
}

/** The repository's choice from `prefs.window`, with malformed values as automatic. */
export function siteChoice({ siteRoot, siteServer }) {
  const folder = chosenRoot(siteRoot);
  // an older version of Heres sets the folder and leaves the server
  if (folder !== null) return { kind: 'folder', folder };
  return isServerKey(siteServer) ? { kind: 'server', key: siteServer } : { kind: 'automatic' };
}

/** The `prefs.window` values that store a choice. */
export function choicePrefs(choice) {
  return { siteRoot: choice.kind === 'folder' ? choice.folder : null, siteServer: choice.kind === 'server' ? choice.key : null };
}

/** The repository's chosen folder from `prefs.window.siteRoot`: a relative folder path, '' for the top level, or null for automatic. */
export function chosenRoot(value) {
  if (value === '') return '';
  if (typeof value !== 'string' || value.includes('\0')) return null;
  return value.split('/').every((segment) => segment !== '' && segment !== '.' && segment !== '..') ? value : null;
}

/** The folder of the project that builds the site in a folder, null for no site found. */
export function projectFolder(root) {
  // public's index.html is a template of the top level's project
  return root === null || root === 'public' ? '' : root;
}

/** The path of the package.json that builds the site in a folder, null for no site found. */
export function packagePath(root) {
  const folder = projectFolder(root);
  return folder === '' ? 'package.json' : `${folder}/package.json`;
}

/** Whether a package.json has a dev or build script, and its framework; text that isn't a JSON object has neither. */
export function parsePackage(text) {
  let content;
  try {
    content = JSON.parse(text);
  } catch {
    // an agent may be writing the file
    content = null;
  }
  const { scripts, dependencies, devDependencies } = record(content);
  const built = ['dev', 'build'].some((name) => typeof record(scripts)[name] === 'string' && scripts[name].trim() !== '');
  const packages = { ...record(dependencies), ...record(devDependencies) };
  return { built, framework: FRAMEWORKS.find(([name]) => Object.hasOwn(packages, name))?.[1] ?? null };
}

/** Where the site shows from, given its folder, null for none, and the servers, null while not looked up: 'files', 'server' or 'none'. */
export function siteSource({ choice, root, built, servers }) {
  if (choice.kind === 'folder') return 'files';
  if (choice.kind === 'server' || built) return 'server';
  if (root !== null) return 'files';
  return servers !== null && servers.length > 0 ? 'server' : 'none';
}

/** What the view shows of a site that was read: its files, a server's page, `pictureSides`' pictures or why none; `lookup`: servers, `error` or null. */
export function siteState({ choice, root, built, lookup, live, pictures = null }) {
  const source = siteSource({ choice, root, built, servers: lookup?.servers ?? null });
  if (source === 'files') return { state: root === null ? 'noSite' : 'files' };
  const found = servedState({ source, choice, lookup, live });
  return found.state !== 'server' && pictures?.state === 'pictures' ? { state: 'pictures', pictures: pictures.sides } : found;
}

function servedState({ source, choice, lookup, live }) {
  if (source === 'server' && !live) return { state: 'notLive' };
  if (lookup === null) return { state: 'findingServer' };
  if (lookup.error !== undefined) return { state: 'error', message: lookup.error };
  if (source === 'none') return { state: 'noSite' };
  const server = pickServer(lookup.servers, choice);
  return server === null ? { state: 'noServer' } : { state: 'server', server };
}

/** The server to show, from the reply's servers in its order, named ones first; null when none can be used. */
export function pickServer(servers, choice) {
  if (choice.kind === 'server') {
    const chosen = servers.find((server) => serverKey(server) === choice.key && offersServer(server));
    if (chosen !== undefined) return chosen;
  }
  const usable = servers.filter((server) => server.state === 'running');
  return usable.find(({ html }) => html === true) ?? usable.find(({ html }) => html === null) ?? usable.find(({ name }) => name !== null) ?? null;
}

/** Whether a server can be chosen: it runs, in the worktree or in a folder outside the repository. */
export function offersServer({ state }) {
  return state === 'running' || state === 'elsewhere';
}

/** How long until the servers are looked up again: 500 ms while one starts, 2 s while the view waits for one, else null. */
export function lookupDelay({ servers, waits }) {
  if (servers.some(({ run }) => run?.phase === 'starting')) return STARTING_MS;
  return waits ? WAITING_MS : null;
}

/** Whether the working files, which a server runs, are what's shown; `newest` is the newest version, `unchanged` whether nothing changed since. */
export function isLive(shown, { newest, unchanged }) {
  switch (shown.view) {
    case 'commit':
      return unchanged && shown.commit === newest;
    case 'uncommitted':
      return true;
    case 'range':
      return shown.head === null;
    default:
      throw new Error(`isLive: expected a view of commit, uncommitted or range, got ${JSON.stringify(shown.view)}`);
  }
}

/** Whether a change reloads a server's page: times in ms, `lastActivity` in s or null, `load.finished` null while it loads. */
export function reloadsPage({ updatesItself, changedAt, lastActivity, load }) {
  if (updatesItself || load.finished === null || lastActivity === null) return false;
  // git-ignored files are no activity, and what the server writes while it answers comes within the second
  return lastActivity >= Math.floor(load.started / 1000) && changedAt - load.finished > SETTLE_MS;
}

/** A server's page after a preview event of its side at `now`; a loaded event without a load is a new address in the same page. */
export function pageAfter({ updatesItself, load }, event, now) {
  const running = load.started !== null && load.finished === null;
  if (event.state === 'loading') return { updatesItself, load: running ? load : { started: now, finished: null } };
  return { updatesItself: event.updatesItself, load: running ? { ...load, finished: now } : load };
}

function parseServer(server) {
  if (typeof server !== 'object' || server === null) throw malformed('a server object', server);
  const { name, origin, state, place, html, instance, launch, run } = server;
  if (!isTextOrNull(name)) throw malformed('a name that is text or null', name);
  if (typeof origin !== 'string' || !ORIGIN.test(origin)) throw malformed('an http or https origin', origin);
  if (!STATES.has(state)) throw malformed('a state of running, notRunning, otherWorktree or elsewhere', state);
  if (!isTextOrNull(place)) throw malformed('a place that is text or null', place);
  if (html !== null && typeof html !== 'boolean') throw malformed('an html that is true, false or null', html);
  if (!isTextOrNull(instance)) throw malformed('an instance that is text or null', instance);
  return { name, origin, state, place, html, instance, launch: parseLaunch(launch), run: parseRun(run) };
}

function parseLaunch(launch) {
  if (launch === null) return null;
  if (typeof launch !== 'object') throw malformed('a launch that is an object or null', launch);
  const { entry, command, folder } = launch;
  if (!Number.isInteger(entry) || entry < 0) throw malformed('a launch entry from 0', entry);
  if (typeof command !== 'string' || command === '') throw malformed('a launch command that is text', command);
  if (typeof folder !== 'string') throw malformed('a launch folder that is text', folder);
  return { entry, command, folder };
}

function parseRun(run) {
  if (run === null) return null;
  if (typeof run !== 'object') throw malformed('a run that is an object or null', run);
  const { id, phase, output, reason } = run;
  if (typeof id !== 'string' || id === '') throw malformed('a run id that is text', id);
  if (!PHASES.has(phase)) throw malformed('a run phase of starting, running or failed', phase);
  if (typeof output !== 'string') throw malformed('a run output that is text', output);
  if (!isTextOrNull(reason)) throw malformed('a run reason that is text or null', reason);
  return { id, phase, output, reason };
}

function isServerKey(value) {
  if (typeof value !== 'string') return false;
  if (value.startsWith('name:')) return value.length > 'name:'.length;
  const port = /^port:([1-9]\d{0,4})$/.exec(value)?.[1];
  return port !== undefined && Number(port) <= MAX_PORT;
}

function isTextOrNull(value) {
  return value === null || typeof value === 'string';
}

function record(value) {
  return typeof value === 'object' && value !== null && !Array.isArray(value) ? value : {};
}

function malformed(expected, value) {
  return new Error(`parseServers: expected ${expected}, got ${JSON.stringify(value)}`);
}
