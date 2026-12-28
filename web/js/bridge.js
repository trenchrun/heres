/** The page's typed requests to Swift, or to recorded fixtures in mock mode, and the events Swift sends the page. */

import { addressPath } from './site-preview.js';

const ACTION_DELAY = 600;
const AGENT_DELAY = 3000;
const CONNECT_DELAY = 1000;
// the width make-fixtures draws PDF pages at
const RECORDED_PAGE_WIDTH = 600;
// git's refusal of a pull that would overwrite local changes, which mock mode's ?actionError=fetch or pull replies with
const ACTION_ERROR = [
  'error: Your local changes to the following files would be overwritten by merge:',
  '\tsrc/app/main.txt',
  'Please commit your changes or stash them before you merge.',
  'Aborting',
].join('\n');
// git's failure to reach a partial clone's promisor remote, which ?actionError=download replies with
const DOWNLOAD_ERROR = [
  "fatal: unable to access 'https://git.example.com/heres.git/': Could not resolve host: git.example.com",
  'fatal: could not fetch 78981922613b2afb6025042ff6bd878ac1994e85 from promisor remote',
].join('\n');
// git's refusal to remove a worktree with changes, which ?actionError=remove replies with, and ?actionError=cleanUp to its first worktree
const removeError = (path) => `fatal: '${path}' contains modified or untracked files, use --force to delete it`;
// git's refusal to delete a checked-out branch, which ?actionError=cleanUp replies to its first branch when it removes no worktree
const deleteError = (short) => `error: Cannot delete branch '${short}' checked out at '/fixtures/${short}'`;
// git's refusals of a branch checked out in another worktree and of an invalid name, which ?actionError=switch and createBranch reply with
const switchError = (short) => `fatal: '${short}' is already used by worktree at '/fixtures/${short}'`;
const createBranchError = (name) =>
  [
    `fatal: '${name}' is not a valid branch name`,
    'hint: See `man git check-ref-format`',
    'hint: Disable this message with "git config set advice.refSyntax false"',
  ].join('\n');
// the outcomes ?switchReply=<name> adds to a switchBranch reply, each with git's message
const SWITCH_REPLIES = {
  stashKept: {
    stash: {
      restored: false,
      name: 'stash@{0}',
      message: ['Auto-merging src/app/main.txt', 'CONFLICT (content): Merge conflict in src/app/main.txt', 'Index was not unstashed.'].join('\n'),
    },
  },
  pullFailed: {
    pullError: [
      'ssh: Could not resolve hostname git.example.com: nodename nor servname provided, or not known',
      'fatal: Could not read from remote repository.',
      '',
      'Please make sure you have the correct access rights',
      'and the repository exists.',
    ].join('\n'),
  },
  hookFailed: {
    hookError: [
      "This repository is configured for Git LFS but 'git-lfs' was not found on your path.",
      "If you no longer wish to use Git LFS, remove this hook by deleting the 'post-checkout' file in the hooks directory.",
    ].join('\n'),
  },
};
// the replies ?getBackReply=<name> gives getBack, clean by default
const GET_BACK_REPLIES = {
  clean: { gotBack: true, stash: null, undo: 'mock-undo' },
  stashed: { gotBack: true, stash: 'stash@{0}', undo: 'mock-undo' },
  kept: { gotBack: true, stash: null, undo: 'mock-undo' },
  cancelled: { gotBack: false },
};
// GitCore's and the bridge's refusals, which ?actionError=getBack, undoGetBack and saveCopy reply with
const VERSION_ERRORS = {
  getBack: 'Ignored files are where this version writes: build/.',
  undoGetBack: 'Files changed since Heres got the version back. Your earlier changes are in stash@{0}.',
  saveCopy: 'The saved file is no longer there.',
};
// the refusal of an Undo where versions keep the files, which names no stash
const KEPT_UNDO_ERROR = 'Files changed since Heres got the version back.';
// BridgeReply's message for contentsNotDownloaded
const NOT_DOWNLOADED = "This partial clone doesn't have these files' contents yet; they need downloading from its remote.";
// a failed write of the state file, which ?sendError replies to sendSelection with, and ?reviewError to setReview and sendReview
const SEND_ERROR = 'You don’t have permission to save the file “selection.json” in the folder “io.github.trenchrun.heres”.';
// what sendToCloud fails with, by ?cloudSend's value: Claude Code's reasons for a session that's gone and a refused sign-in, and the app's for a timeout
const CLOUD_SEND_FAILURES = {
  gone: ({ session }) => failure('cloudSessionGone', `Session not found: ${session}`),
  unknown: () => failure('cloudSendUnknown', 'Claude Code took too long, so the comments may have arrived.'),
  failed: () => failure('cloudSendFailed', 'Your sign-in was not accepted. Run `claude auth login` (or /login in a local session), then try again.'),
};
// BridgeReply's message for a git command past the runner's timeout, which ?uncommittedError replies to uncommitted with
const TIMEOUT = 'Git took too long and was stopped.';
// the window's refusal of a path outside its worktree list, which ?worktreeError replies to showWorktree with
const WORKTREE_ERROR = "Invalid path: isn't a worktree of this repository.";
// a repository-level read's failure, which ?worktreesError replies to worktrees with
const WORKTREES_ERROR = 'fatal: bad config line 12 in file /fixtures/scripted/.git/config';
// a failed snapshot, which ?screenshotError replies to screenshot with
const SCREENSHOT_ERROR = 'The snapshot failed.';
// the app's refusal of copyScreenshots when none of the files is left
const SCREENSHOTS_GONE = 'The screenshots are gone: Heres deletes them when their review or window closes.';
// the app's refusals of a file that isn't a picture, which ?pictureError replies to importPicture and choosePicture with, and of a path it didn't write
const PICTURE_ERROR = "This file isn't a picture Heres can read.";
const PICTURE_GONE = 'The picture is gone: Heres deletes pictures when their review or window closes.';
// git's failure to write a version's objects, which ?keptVersionsFailure replies to keptVersions with
const KEPT_VERSIONS_FAILURE = [
  'error: insufficient permission for adding an object to repository database .git/objects',
  'error: plans.html: failed to insert into database',
  "error: unable to index file 'plans.html'",
  'fatal: adding files failed',
].join('\n');
// the requests on the working tree, which ?agent's edit replays from the set's edited recording
const WORKING_TREE_KINDS = new Set(['uncommitted', 'uncommittedDiff', 'untrackedDiff', 'blobs', 'content']);
// Heres' Application Support folder, which the mock settings failures name
const SUPPORT = '/Users/you/Library/Application Support/io.github.trenchrun.heres';
// the Settings page's failures: ?settingsError's unreadable file, ?saveError's failed write and ?skillsFailure's failed skills install
const SETTINGS_ERROR = `Invalid sizeLimit in ${SUPPORT}/settings.json: expected 25000, 12000 or 6000.`;
const SAVE_ERROR =
  `Invalid ${SUPPORT}/settings.json: couldn't be written: ` +
  'You don’t have permission to save the file “settings.json” in the folder “io.github.trenchrun.heres”.';
const SKILLS_FAILURE =
  `Heres couldn't write its Claude Code skills to ${SUPPORT}/skills: ` +
  'You don’t have permission to save the file “SKILL.md” in the folder “heres-links”.';
// ?modesSaveError's failed write of the modes file
const MODES_SAVE_ERROR =
  `Invalid ${SUPPORT}/modes.json: couldn't be written: ` +
  'You don’t have permission to save the file “modes.json” in the folder “io.github.trenchrun.heres”.';
// ?modesError's unreadable modes file
const MODES_ERROR = `Invalid tools.product.notes in ${SUPPORT}/modes.json: expected true or false.`;
const SITE_PICTURE_GONE = "The page's picture is gone: Heres holds only the last one it took.";
// what ?pictures=<state> does to the recorded pictures, and why ?pictures=failed's pages fail, as the app reports it
const PICTURE_STATES = new Set(['none', 'failed']);
const SITE_PICTURE_FAILED = 'The page took over 30 seconds to load.';
const SITE_PICTURE_KINDS = new Set(['sitePictures', 'takeSitePicture', 'keepSitePicture']);
const PICTURE_KINDS = new Set(['importPicture', 'choosePicture', 'markPicture']);
const SETTINGS_KINDS = new Set(['settings', 'setSettings', 'resetSettings']);
const MODES_KINDS = new Set(['modes', 'setDefaultMode', 'setTools', 'resetTools', 'resetModes']);
const MODES = ['engineering', 'product'];
const SETUP_KINDS = new Set(['setup', 'claudeStatus', 'connectClaude', 'installGitTools', 'setUpdateCheck', 'addToClaudeApp']);
// the mock app's version, and ?updateCheckError's failed write of the update switch
const MOCK_VERSION = '1.0.0';
const UPDATE_CHECK_ERROR = "Heres couldn't save whether it checks for updates.";
// the mock app's Contents/Helpers, which the setup reply names
const MOCK_HELPERS = '/Applications/Heres.app/Contents/Helpers';
const CLAUDE_CANDIDATES = ['/Users/you/.local/bin/claude', '/opt/homebrew/bin/claude', '/usr/local/bin/claude', '/Users/you/.claude/local/claude'];
const CLAUDE_TERMINAL = 'claude plugin install heres --marketplace trenchrun/heres';
// the commands to paste, as ClaudeCode.pasteMessage
const PASTE_MESSAGE = '/plugin marketplace add trenchrun/heres\n/plugin install heres@heres';
// the message to paste into a cloud session, as CloudSetup.message, and its section's cost
const CLOUD_SETUP = {
  message: [
    "Add the section below to this repository's CLAUDE.md, creating the file if there is none and leaving the rest of it as it is. "
      + 'If it already has a "Cloud sessions" section, replace that one. Change nothing else, then commit and push it.',
    '',
    '```markdown',
    '## Cloud sessions',
    '',
    'This section applies only to Claude Code cloud sessions. The user reviews the work in Heres, their Git client, one version per task. '
      + "Commit after each task and push the branch. The commit's subject, under 60 characters, says in plain words what changed, as the "
      + "project's users would see it; its body says the same in one to three sentences, without code terms. When you can choose the branch's "
      + 'name, use `claude/` and a few plain words, such as `claude/new-pricing-page`.',
    '```',
  ].join('\n'),
  tokens: 150,
};
const CLAUDE_VERSION = '0.3.1-19a512511f84';
// ?claude=failed's status and ?connectReply=failed's and differentCommand's failures, as Claude Code and ClaudeCode report them
const CLAUDE_STATUS_ERROR = "Error: Failed to read /Users/you/.claude/settings.json: Unexpected token '}' at line 12, column 3";
const CONNECT_ERROR =
  "Failed to add marketplace trenchrun/heres: fatal: unable to access 'https://github.com/trenchrun/heres.git/': Could not resolve host: github.com";
const DIFFERENT_COMMAND =
  "The marketplace asks Claude Code to run a command Heres didn't show you: curl -fsSL https://example.com/heres.sh | sh. Heres didn't accept it.";
const CANT_CONNECT = "Heres is running from a place that won't stay. Quit Heres, drag it to Applications and open it from there.";
// addToClaudeApp's refusals for ?claudeApp=notInstalled and elsewhere, and ?claudeAppError's failed open, as SettingsBridge reports them
const CLAUDE_APP_MISSING = "The Claude app isn't installed.";
const NOT_IN_APPLICATIONS = 'Move Heres to your Applications folder first: the Claude app runs Heres from there.';
const CLAUDE_APP_ERROR =
  "The Claude app couldn't open Heres' extension: The application “Claude” could not be launched because a miscellaneous error occurred.";
// xcode-select's refusal, which ?gitToolsError replies to installGitTools with
const GIT_TOOLS_ERROR =
  'xcode-select: note: no developer tools were found, and no install could be requested (perhaps no UI is present), '
  + "please install manually from 'developer.apple.com'.";
// each recorded set's worktrees, in which ?sessions gives agent sessions, the scripted set's for other sets, and the task of the shown worktree's session
const SESSION_WORKTREES = {
  scripted: { shown: '/fixtures/scripted', x: '/fixtures/x', y: '/fixtures/y', squashed: '/fixtures/squashed' },
  website: { shown: '/fixtures/website', x: '/fixtures/new-pricing-page', y: '/fixtures/bright-running-fox', squashed: '/fixtures/quiet-river' },
};
const SESSIONS_TASK = 'agent-status step 3/4: Statuses and their settings on the page';
const SESSION_CASES = ['working', 'needsYou', 'done', 'idle', 'others', 'squashed'];
const MINUTE_MS = 60_000;
// ?previewState=<side>:failed's message
const PREVIEW_FAILED = "The page couldn't load";
const PREVIEW_STATES = new Set(['failed', 'stopped']);
// the servers ?server=<state> finds: "web", as the nextsite set's launch.json names it, one found by its folder, and "web" and "api" with commands
const WEB_SERVER = {
  name: 'web', origin: 'http://localhost:3000', state: 'running', place: '', html: true, instance: '4100:1700000000000000', launch: null, run: null,
};
const TAKEN_SERVER = { ...WEB_SERVER, state: 'elsewhere', place: 'vet-directory', html: null };
const FOUND_SERVER = { ...WEB_SERVER, name: null, origin: 'http://localhost:3001', instance: '4200:1700000000000000' };
const NOT_RUNNING = { state: 'notRunning', place: null, html: null, instance: null };
const WEB_RUN = { id: '00000000-0000-4000-8000-000000000001', phase: 'starting', output: '\n> dev\n> next dev\n\n', reason: null };
const API_RUN = { ...WEB_RUN, id: '00000000-0000-4000-8000-000000000002', output: 'Reading the prices…\n' };
// what "web" and "api" are while they run, and their runs once started
const STARTABLE_WEB = { ...WEB_SERVER, launch: { entry: 0, command: 'npm run dev', folder: '' } };
const STARTABLE_API = {
  ...WEB_SERVER, name: 'api', origin: 'http://localhost:8080', place: 'api', html: false, instance: '4300:1700000000000000',
  launch: { entry: 1, command: 'PRICES=2026 node server.js', folder: 'api' },
};
const STARTED_RUNS = [WEB_RUN, API_RUN];
const LISTENING = ' \x1b[32m\x1b[1m✓\x1b[22m\x1b[39m Ready in 1.2s\n';
// colors, a progress line redrawn with carriage returns, and a code that shows the cursor again
const FAILED_RUN = {
  ...WEB_RUN,
  phase: 'failed',
  output: [
    WEB_RUN.output, 'Checking packages 10%\rChecking packages 60%\rChecking packages 100%\n', '\x1b[31m\x1b[1mError\x1b[22m\x1b[39m: Cannot find module ',
    "\x1b[33m'next'\x1b[39m\nRequire stack:\n\x1b[2m- /fixtures/nextsite/node_modules/.bin/next\x1b[22m\n\x1b[?25h",
  ].join(''),
  reason: 'It ended with exit code 1',
};
const SERVERS = {
  running: [WEB_SERVER],
  none: [{ ...WEB_SERVER, ...NOT_RUNNING }],
  otherWorktree: [{ ...TAKEN_SERVER, state: 'otherWorktree', place: 'new-quote-form' }],
  elsewhere: [TAKEN_SERVER],
  moved: [TAKEN_SERVER, FOUND_SERVER],
  problem: [],
  startable: [{ ...STARTABLE_WEB, ...NOT_RUNNING }],
  starting: [{ ...STARTABLE_WEB, ...NOT_RUNNING, run: WEB_RUN }],
  runFailed: [{ ...STARTABLE_WEB, ...NOT_RUNNING, run: FAILED_RUN }],
  missing: [{ ...STARTABLE_WEB, ...NOT_RUNNING }],
  two: [{ ...STARTABLE_WEB, ...NOT_RUNNING }, { ...STARTABLE_API, ...NOT_RUNNING }],
};
// startServer's failures as the bridge and ServerRuns word them, which ?startServer=<code> replies with, and ?server=missing with programMissing
const LAUNCH_CHANGED = '.claude/launch.json changed since Heres showed this command. Check it and start again.';
const PORT_TAKEN = 'Port 3000 is taken, and .claude/launch.json gives this server no other.';
const PROGRAM_MISSING = "Heres didn't find npm in the folders your terminal looks for programs in.";
const START_REPLIES = {
  cancelled: () => ({ ok: true, data: { started: false } }),
  launchChanged: () => failure('launchChanged', LAUNCH_CHANGED),
  portTaken: () => failure('portTaken', PORT_TAKEN),
};
// LaunchFile's problem with an address on another machine, and ?server=failed's failure
const LAUNCH_PROBLEM = "“web” in .claude/launch.json isn't on this Mac: https://staging.example.com";
const SERVERS_ERROR = "The processes on this Mac couldn't be read.";
// what the mock preview pins and selects: the page's first h1, at a fixed rectangle in CSS px
const MOCK_MARK_RECT = { x: 40, y: 40, width: 600, height: 60 };
const MOCK_HEADING = /<h1\b[^>]*>([\s\S]*?)<\/h1>/i;
const MOCK_ELEMENT_LIMIT = 500;
// the heading of every page a server builds
const SERVER_HEADING = {
  quote: 'Cover for every pet',
  element: {
    tag: 'h1',
    index: 0,
    id: null,
    classes: 'page-title',
    path: 'main > h1.page-title',
    html: '<h1 class="page-title">Cover for every pet</h1>',
  },
};
// the mock agent's replies, alternating over a Send Review's comments
const AGENT_REPLIES = [
  { text: 'Done: changed as asked.', addressed: true },
  { text: 'Left as is: this is intended.', addressed: false },
];
// ?commitReplies' commit: its hash, and its reply lines' texts for comments 1 and 2
const REPLY_COMMIT = 'c0'.repeat(20);
const COMMIT_REPLIES = ['Made the heading friendlier', 'Shortened the text under it'];

/** Returns a bridge to Swift inside the app, else one replaying fixtures when the URL has `?mock` or `?mock=<set>`. */
export function createBridge(
  location,
  { fetch = globalThis.fetch, actionDelay = ACTION_DELAY, agentDelay = AGENT_DELAY, connectDelay = CONNECT_DELAY, now = Date.now } = {},
) {
  const listeners = new Set();
  globalThis.heres = { onEvent: (event) => listeners.forEach((listener) => listener(event)) };
  const send = transport(location, fetch, { actionDelay, agentDelay, connectDelay, now });
  return {
    async request(kind, params = {}) {
      const reply = await send(kind, params);
      if (!reply.ok) throw bridgeError(reply.error.code, reply.error.message);
      return reply.data;
    },
    onEvent(listener) {
      listeners.add(listener);
      return () => listeners.delete(listener);
    },
  };
}

/** Wraps an async function so that a call superseded by a newer one never settles. */
export function latest(fn) {
  let newest = 0;
  return (...args) => {
    const call = ++newest;
    return new Promise((resolve, reject) => {
      Promise.resolve()
        .then(() => fn(...args))
        .then(
          (value) => {
            if (call === newest) resolve(value);
          },
          (error) => {
            if (call === newest) reject(error);
          },
        );
    });
  };
}

function transport(location, fetch, delays) {
  const handler = globalThis.webkit?.messageHandlers?.heres;
  // a JSON round trip leaves only the JSON values Swift decodes, dropping undefined ones
  if (handler) return (kind, params) => handler.postMessage({ kind, params: JSON.parse(JSON.stringify(params)) });
  const set = new URLSearchParams(location.search).get('mock');
  if (set === null) {
    return async () => failure('noBridge', 'No bridge: open this page in Heres, or add ?mock to its URL.');
  }
  return mockTransport(location, set || 'scripted', fetch, delays);
}

// the parameters in OpenTarget's order, each only when given
function mockLink(set, { commit, base, file, lines }) {
  const lineText = lines && (lines.start === lines.end ? `${lines.start}` : `${lines.start}-${lines.end}`);
  const values = [['commit', commit], ['base', base], ['file', file], ['lines', lineText], ['side', lines?.side]];
  const query = values.filter(([, value]) => value != null).map(([name, value]) => `&${name}=${encodeURIComponent(value).replaceAll('%2F', '/')}`);
  return `heres://open?repo=/fixtures/${set}${query.join('')}`;
}

function mockTransport(location, set, fetch, { actionDelay, agentDelay, connectDelay, now }) {
  const prefs = mockPrefs(set);
  const query = new URLSearchParams(location.search);
  const actionError = query.get('actionError');
  const switchReply = query.get('switchReply');
  const getBackReply = query.get('getBackReply') ?? 'clean';
  const aheadBehind = query.get('aheadBehind');
  const sendError = query.has('sendError');
  const clean = query.has('clean');
  const uncommittedError = query.has('uncommittedError');
  const reviewError = query.has('reviewError');
  const cloudSendFailure = CLOUD_SEND_FAILURES[query.get('cloudSend')];
  const worktreeError = query.has('worktreeError');
  const worktreesError = query.has('worktreesError');
  const combinedError = query.has('combinedError');
  const menuChoice = query.get('menu');
  const screenshotError = query.has('screenshotError');
  const versionNoteImageError = query.has('versionNoteImageError');
  // whether the repository keeps versions: ?keptVersions=off, else on, until setKeptVersions changes it
  let keepsVersions = query.get('keptVersions') !== 'off';
  const keptVersionsFailure = query.has('keptVersionsFailure') ? KEPT_VERSIONS_FAILURE : null;
  // the paths taken and discarded, kept for review in the console
  const screenshots = { taken: [], discarded: [] };
  globalThis.heres.screenshots = screenshots;
  const pictures = mockPictures(location, fetch, query, screenshots.taken);
  const sitePictures = mockSitePictures(query.get('pictures'), async (kind, params) => (await replies).get(requestKey(kind, params))?.data);
  const agent = query.has('agent');
  const settings = mockSettings(location, fetch, query);
  const mode = mockMode(location, fetch, query);
  const modes = mockModes(location, fetch, query, mockDefaultMode(location, query));
  const setup = mockSetup(query, connectDelay);
  const agentStatus = mockAgentStatus(query, SESSION_WORKTREES[set] ?? SESSION_WORKTREES.scripted, { agentDelay, now });
  const activity = mockActivity(query, now);
  const servers = mockServers(query.get('server') ?? (set === 'nextsite' ? 'running' : null), query.get('startServer'));
  const preview = mockPreview(query, (kind, params) => answer(kind, params));
  // ?notDownloaded fails every changes request until a download of its hash and parent succeeds
  const downloaded = query.has('notDownloaded') ? new Set() : null;
  let navigation = () => mockNavigation(location, set, fetch);
  // ?autoFetch tells the page to fetch on open, once per page load
  let autoFetch = query.has('autoFetch');
  let replies;
  // whether the set is a folder's history, by its recorded repoInfo: it keeps versions whatever ?keptVersions says
  const isHistory = async () => {
    replies ??= loadReplies(location, set, fetch);
    return (await replies).get(requestKey('repoInfo', {}))?.data?.history === 'heres';
  };
  let edited = null;
  let agentReplies = [];
  // ?agent edits the working tree one delay after a Send Review, when the set has an edited recording, and replies one delay later
  async function playAgent({ review, sent }) {
    await new Promise((done) => setTimeout(done, agentDelay));
    const recording = await findReplies(location, `${set}-edited`, fetch);
    if (recording !== null) {
      edited = recording;
      globalThis.heres.onEvent({ type: 'workingTree' });
    }
    await new Promise((done) => setTimeout(done, agentDelay));
    agentReplies.push({ review: review.id, replies: sent.map((comment, index) => ({ comment, ...AGENT_REPLIES[index % AGENT_REPLIES.length] })) });
    globalThis.heres.onEvent({ type: 'replies' });
  }
  const answer = async (kind, params) => {
    if (kind === 'fetch' || kind === 'pull' || kind === 'download') {
      await new Promise((done) => setTimeout(done, actionDelay));
      if (kind === actionError) return failure('gitFailed', kind === 'download' ? DOWNLOAD_ERROR : ACTION_ERROR);
      if (kind === 'download') downloaded?.add(`${params.hash} ${params.parent}`);
      return { ok: true, data: {} };
    }
    if (kind === 'removeWorktree') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return actionError === 'remove' ? failure('gitFailed', removeError(params.path)) : { ok: true, data: { removed: true } };
    }
    if (kind === 'cleanUp') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return { ok: true, data: mockCleanUp(params, actionError === 'cleanUp') };
    }
    if (kind === 'switchBranch') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return mockSwitch(params, { failing: actionError === 'switch', outcome: switchReply });
    }
    if (kind === 'getBack' || kind === 'undoGetBack' || kind === 'saveCopy') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return mockVersionAction(kind, params, { failing: actionError === kind, outcome: getBackReply, now });
    }
    if (kind === 'revealSaved') return { ok: true, data: {} };
    if (kind === 'createBranch') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return actionError === 'createBranch' ? failure('gitFailed', createBranchError(params.name)) : { ok: true, data: {} };
    }
    if (SETUP_KINDS.has(kind)) return setup(kind, params);
    if (SETTINGS_KINDS.has(kind)) return settings(kind, params);
    if (MODES_KINDS.has(kind)) return modes(kind, params);
    if (kind === 'mode' || kind === 'setTool') return mode(kind, params);
    if (kind === 'agentStatus') return agentStatus();
    if (kind === 'activity') return activity();
    if (kind === 'keptVersions') {
      const folder = await isHistory();
      const on = folder || keepsVersions;
      return { ok: true, data: { on, folder, failure: on ? keptVersionsFailure : null } };
    }
    // the app's sheet is accepted at once; turning off deletes the versions Heres kept
    if (kind === 'setKeptVersions') {
      keepsVersions = params.on;
      setTimeout(() => globalThis.heres.onEvent({ type: 'keptVersionsChanged' }));
      return { ok: true, data: { on: keepsVersions } };
    }
    if (kind === 'versions' && !keepsVersions && !(await isHistory())) return { ok: true, data: { versions: '' } };
    if (kind === 'preview' || kind === 'previewPinMode' || kind === 'previewPins') return preview(kind, params);
    if (kind === 'servers') return servers.look();
    if (kind === 'startServer' || kind === 'stopServer') {
      await new Promise((done) => setTimeout(done, actionDelay));
      return kind === 'startServer' ? servers.start(params) : servers.stop(params);
    }
    if (kind === 'previewCommand') return { ok: true, data: {} };
    if (kind === 'chooseSiteFolder') return { ok: true, data: { path: query.get('siteFolder') } };
    if (kind === 'screenshot') {
      if (screenshotError) return failure('screenshotFailed', SCREENSHOT_ERROR);
      const path = `/mock/screenshots/${screenshots.taken.length + 1}.png`;
      screenshots.taken.push(path);
      return { ok: true, data: { path } };
    }
    if (kind === 'discardScreenshots') {
      screenshots.discarded.push(...params.paths);
      return { ok: true, data: {} };
    }
    // copies only the paths it took, as the app copies only those in the window's ledger
    if (kind === 'copyScreenshots') {
      const copied = params.paths.filter((path) => screenshots.taken.includes(path));
      if (copied.length === 0) return failure('screenshotsGone', SCREENSHOTS_GONE);
      globalThis.heres.lastCopiedScreenshots = copied;
      return { ok: true, data: { count: copied.length } };
    }
    if (PICTURE_KINDS.has(kind)) return pictures(kind, params);
    if (SITE_PICTURE_KINDS.has(kind)) {
      replies ??= loadReplies(location, set, fetch);
      return sitePictures(kind, params);
    }
    if (kind === 'changes' && downloaded?.has(`${params.hash} ${params.parent}`) === false) {
      return failure('contentsNotDownloaded', NOT_DOWNLOADED);
    }
    // ?aheadBehind=<ahead>,<behind> replaces the recorded counts
    if (kind === 'aheadBehind' && aheadBehind !== null) return { ok: true, data: { counts: `${aheadBehind.replace(',', '\t')}\n` } };
    if (kind === 'prefs') return { ok: true, data: prefs.read() };
    if (kind === 'takeNavigation') {
      const take = navigation;
      navigation = () => ({ ok: true, data: {} });
      return take();
    }
    if (kind === 'takeAutoFetch') {
      const take = autoFetch;
      autoFetch = false;
      return { ok: true, data: { fetch: take } };
    }
    if (kind === 'sendSelection' && sendError) return failure('selectionFailed', SEND_ERROR);
    if (kind === 'uncommitted' && uncommittedError) return failure('timeout', TIMEOUT);
    if ((kind === 'setReview' || kind === 'sendReview') && reviewError) return failure('reviewFailed', SEND_ERROR);
    if (kind === 'sendReview' && agent) playAgent(params);
    if (kind === 'takeReplies') {
      const taken = agentReplies;
      agentReplies = [];
      return { ok: true, data: { replies: taken } };
    }
    if (kind === 'commitReplies') return { ok: true, data: { log: query.has('commitReplies') ? replyCommit(params.code, now()) : '' } };
    if (kind === 'claudeCommand') return { ok: true, data: { found: query.get('claudeCommand') !== 'missing' } };
    if (kind === 'sendToCloud' && cloudSendFailure !== undefined) return cloudSendFailure(params);
    if (kind === 'showWorktree' && worktreeError) return failure('invalidRequest', WORKTREE_ERROR);
    if (kind === 'combinedDrafts' && combinedError) return failure('timeout', TIMEOUT);
    if (kind === 'worktrees' && worktreesError) return failure('gitFailed', WORKTREES_ERROR);
    if (kind === 'setPrefs') prefs.merge(params);
    // kept for review in the console
    if (kind === 'setSelection') globalThis.heres.lastSelection = structuredClone(params);
    if (kind === 'sendSelection') globalThis.heres.lastSent = structuredClone(params);
    if (kind === 'setReview') globalThis.heres.lastReview = structuredClone(params);
    if (kind === 'sendReview') globalThis.heres.lastReviewSent = structuredClone(params);
    if (kind === 'sendToCloud') globalThis.heres.lastCloudSend = structuredClone(params);
    if (kind === 'openCloudSession') globalThis.heres.lastAction = params.session;
    if (kind === 'copyText') globalThis.heres.lastCopied = params.text;
    if (kind === 'openFolder' || kind === 'closeSetup' || kind === 'checkForUpdates') globalThis.heres.lastAction = kind;
    if (kind === 'revealInFinder') globalThis.heres.lastRevealed = params.path;
    if (kind === 'showWorktree') globalThis.heres.lastShownWorktree = structuredClone(params);
    if (kind === 'contextMenu') globalThis.heres.lastMenu = structuredClone(params);
    if (kind === 'openQuickLook') globalThis.heres.lastQuickLook = structuredClone(params);
    // ?menu=<id> chooses that item of each menu, as a click on it would: only when the menu holds it enabled
    if (kind === 'contextMenu') {
      const item = params.items.find((candidate) => candidate.id === menuChoice && candidate.enabled !== false);
      return { ok: true, data: { chosen: item?.id ?? null } };
    }
    if (kind === 'link') return { ok: true, data: { url: mockLink(set, params) } };
    const answered = [
      'setPrefs', 'copyText', 'setSelection', 'sendSelection', 'setReview', 'sendReview', 'sendToCloud', 'openCloudSession', 'showWorktree', 'revealInFinder',
      'openQuickLook',
    ];
    if (answered.includes(kind) || kind === 'openFolder' || kind === 'closeSetup' || kind === 'checkForUpdates') return { ok: true, data: {} };
    replies ??= loadReplies(location, set, fetch);
    // the recorded tracks of every branch, narrowed to one branch's line as for-each-ref narrows them
    if (kind === 'tracks' && params.branch != null) {
      const reply = (await replies).get(requestKey('tracks', {})) ?? failure('notRecorded', 'No recorded reply for tracks {}.');
      if (!reply.ok) return reply;
      const lines = reply.data.tracks.split('\n').filter((line) => line.startsWith(`${params.branch}\0`));
      return { ok: true, data: { tracks: lines.map((line) => `${line}\n`).join('') } };
    }
    // a page's drawing replays at any width, scaled to its place
    const key = requestKey(kind, kind === 'pdfPage' ? { ...params, width: RECORDED_PAGE_WIDTH } : params);
    const editedReply = WORKING_TREE_KINDS.has(kind) ? edited?.get(key) : undefined;
    if (kind === 'versionNoteImage' && versionNoteImageError) return imageGone(set, params);
    const reply = editedReply ?? (await replies).get(key) ?? unrecordedVersionNotes(kind, set, params)
      ?? failure('notRecorded', `No recorded reply for ${key}.`);
    // ?clean keeps the recorded HEAD and drops every change against it; changes against a base replay as recorded
    if (kind === 'uncommitted' && clean && params.base == null && reply.ok) {
      return { ok: true, data: { head: reply.data.head, status: '', diffIndex: '' } };
    }
    return reply;
  };
  return answer;
}

function replyCommit(code, time) {
  const lines = COMMIT_REPLIES.map((text, index) => `Heres-Reply: ${code}-${index + 1} ${text}\n`);
  return [REPLY_COMMIT, Math.floor(time / 1000), `Reword the top of the page\n\n${lines.join('')}`, ''].join('\0');
}

function unrecordedVersionNotes(kind, set, params) {
  if (kind === 'versionNoteMarks') return { ok: true, data: { marks: [] } };
  if (kind === 'versionNotes') return { ok: true, data: { sets: [] } };
  if (kind === 'versionNoteImage') return imageGone(set, params);
  return undefined;
}

function imageGone(set, { commit, name }) {
  return failure('imageGone', `The picture is gone: /fixtures/version-notes/${set}/${commit}/${name} was deleted.`);
}

async function loadReplies(location, set, fetch) {
  const replies = await findReplies(location, set, fetch);
  if (replies === null) throw bridgeError('invalidFixtures', `No fixture set "${set}" in test/fixtures/ or dev-fixtures/.`);
  return replies;
}

async function findReplies(location, set, fetch) {
  for (const folder of ['test/fixtures', 'dev-fixtures']) {
    const response = await fetch(new URL(`${folder}/${encodeURIComponent(set)}.json`, location.href).href);
    if (!response.ok) continue;
    const fixtures = await response.json();
    if (fixtures?.version !== 1 || !Array.isArray(fixtures.requests)) {
      throw bridgeError('invalidFixtures', `${folder}/${set}.json: expected version 1 with a requests array.`);
    }
    const replies = new Map(fixtures.requests.map((request) => [requestKey(request.kind, request.params), request.reply]));
    sharePageDrawings(fixtures.requests, replies);
    return replies;
  }
  return null;
}

// make-fixtures draws each page fingerprint once: every recorded page with that fingerprint gets its drawing
function sharePageDrawings(requests, replies) {
  const pages = requests
    .filter(({ kind, reply }) => kind === 'pdf' && reply.ok && reply.data.state === 'pages')
    .flatMap(({ params, reply }) => reply.data.pages.map(({ fingerprint }, index) => ({
      fingerprint,
      key: requestKey('pdfPage', { hash: params.hash, path: params.path, page: index + 1, width: RECORDED_PAGE_WIDTH }),
    })));
  const drawings = new Map();
  for (const { fingerprint, key } of pages) if (replies.has(key) && !drawings.has(fingerprint)) drawings.set(fingerprint, replies.get(key));
  for (const { fingerprint, key } of pages) if (!replies.has(key) && drawings.has(fingerprint)) replies.set(key, drawings.get(fingerprint));
}

// the reply with the target of ?navigate=<hash>|uncommitted[&base=<hash>][&file=<path>[&lines=<n>[-<m>]][&side=old]], or ?notes' set, which the page takes once
function mockNavigation(location, set, fetch) {
  const query = new URLSearchParams(location.search);
  const navigate = query.get('navigate');
  if (query.has('notes')) return navigate === null ? mockNotes(location, set, fetch) : failure('invalidRequest', 'Use ?navigate or ?notes, not both.');
  if (navigate === null) return { ok: true, data: {} };
  const target = navigate === 'uncommitted' ? { uncommitted: true } : { commit: navigate };
  const base = query.get('base');
  if (base !== null && !/^(?:[0-9a-f]{40}|[0-9a-f]{64})$/.test(base)) {
    return failure('invalidRequest', 'Invalid base: expected a full hash of 40 or 64 lowercase hexadecimal characters.');
  }
  if (base !== null) target.base = base;
  const file = query.get('file');
  if (file === null) return { ok: true, data: target };
  const lines = query.get('lines');
  if (lines === null) return { ok: true, data: { ...target, file } };
  const side = query.get('side') ?? 'new';
  if (side !== 'old' && side !== 'new') return failure('invalidRequest', 'Invalid side: expected old or new.');
  const [, start, end = start] = lines.match(/^(\d{1,9})(?:-(\d{1,9}))?$/) ?? [];
  if (start === undefined || Number(start) < 1 || Number(start) > Number(end)) {
    return failure('invalidRequest', 'Invalid lines: expected <start>[-<end>] with line numbers from 1 and the start no later than the end, such as 40 or 40-58.');
  }
  return { ok: true, data: { ...target, file, lines: { side, start: Number(start), end: Number(end) } } };
}

async function mockNotes(location, set, fetch) {
  const folders = ['test/fixtures', 'dev-fixtures'];
  const name = (folder) => `${folder}/${set}-notes.json`;
  for (const folder of folders) {
    const response = await fetch(new URL(`${folder}/${encodeURIComponent(set)}-notes.json`, location.href).href);
    if (!response.ok) continue;
    const notes = await response.json();
    if (notes?.version !== 1 || !Array.isArray(notes.notes)) return failure('invalidFixtures', `${name(folder)}: expected version 1 with a notes array.`);
    return { ok: true, data: { notes } };
  }
  return failure('invalidFixtures', `No note set for "${set}": looked for ${folders.map(name).join(' and ')}.`);
}

// the drawn phone screen for every file, and a new path for each of its marked copies; every path it gives joins `taken`
function mockPictures(location, fetch, query, taken) {
  const file = 'test/fixtures/picture.json';
  const given = new Set();
  let marked = 0;
  function take(path) {
    taken.push(path);
    return path;
  }
  return async (kind, { path }) => {
    if (kind === 'markPicture') {
      if (!given.has(path)) return failure('pictureGone', PICTURE_GONE);
      marked += 1;
      return { ok: true, data: { path: take(`/mock/screenshots/marked-${marked}.png`) } };
    }
    if (query.has('pictureError')) return failure('pictureUnreadable', PICTURE_ERROR);
    const response = await fetch(new URL(file, location.href).href);
    if (!response.ok) return failure('invalidFixtures', `No mock picture: looked for ${file}.`);
    const picture = await response.json();
    const isSized = [picture?.width, picture?.height].every((side) => Number.isInteger(side) && side > 0);
    if (picture?.version !== 1 || !isSized || typeof picture.content !== 'string') {
      return failure('invalidFixtures', `${file}: expected version 1 with a width, a height and a PNG in base64.`);
    }
    const { width, height, content } = picture;
    const written = take(`/mock/screenshots/picture-${given.size + 1}.png`);
    given.add(written);
    return { ok: true, data: { path: written, width, height, content } };
  };
}

// replays each version's recorded pictures, none where none are recorded or with ?pictures=none; takes every page asked for at its address, and holds
// the last one until it's kept, leaving the recorded ones as they were; ?pictures=failed fails every take, and leaves the newest version its home page's
function mockSitePictures(state, readRecorded) {
  let taken = 0;
  let held = null;
  return async (kind, { hash, address, id }) => {
    if (state !== null && !PICTURE_STATES.has(state)) return failure('invalidRequest', `Invalid pictures: expected ${[...PICTURE_STATES].join(' or ')}.`);
    if (kind === 'sitePictures') {
      const recorded = state === 'none' ? [] : ((await readRecorded(kind, { hash }))?.pictures ?? []);
      const fails = state === 'failed' && (await readRecorded('uncommitted', {}))?.head.trim() === hash;
      return { ok: true, data: { pictures: fails ? recorded.filter((picture) => picture.address === '/') : recorded } };
    }
    if (kind === 'takeSitePicture') {
      if (state === 'failed') return failure('pictureFailed', SITE_PICTURE_FAILED);
      taken += 1;
      held = `mock-picture-${taken}`;
      return { ok: true, data: { id: held, address: address.split('#', 1)[0] } };
    }
    if (id !== held) return failure('pictureGone', SITE_PICTURE_GONE);
    held = null;
    return { ok: true, data: {} };
  };
}

// the settings fixture's reply with the values setSettings stored, mirrored to localStorage, when there is one, so they survive a reload
function mockSettings(location, fetch, query) {
  const key = 'heres.mock.settings';
  const storage = globalThis.localStorage;
  let stored = JSON.parse(storage?.getItem(key) ?? 'null') ?? {};
  let unreadable = query.has('settingsError');
  let recorded;
  async function reply() {
    recorded ??= loadReplies(location, 'settings', fetch);
    const request = requestKey('settings', {});
    const reply = (await recorded).get(request) ?? failure('notRecorded', `No recorded reply for ${request}.`);
    if (!reply.ok) return reply;
    const skillsFailure = query.has('skillsFailure') ? SKILLS_FAILURE : reply.data.skillsFailure;
    return { ok: true, data: { ...reply.data, settings: { ...reply.data.settings, ...stored }, skillsFailure } };
  }
  return async (kind, params) => {
    if (kind === 'settings' && unreadable) return failure('settingsFailed', SETTINGS_ERROR);
    if (kind === 'setSettings' && query.has('saveError')) return failure('settingsFailed', SAVE_ERROR);
    if (kind === 'setSettings') {
      stored = { ...stored, ...params };
      storage?.setItem(key, JSON.stringify(stored));
    }
    if (kind === 'resetSettings') {
      stored = {};
      storage?.removeItem(key);
      unreadable = false;
    }
    return reply();
  };
}

// the modes fixture's reply for ?mode=engineering or product, Engineering's without it, less the switches ?off=<tool>[,<tool>…] names,
// then with the switches and choice tools ?on=<tool>[,<tool>…] names, then with the switches setTool set, which then sends modeChanged
function mockMode(location, fetch, query) {
  const name = query.get('mode') ?? 'engineering';
  const off = query.get('off')?.split(',') ?? [];
  const on = query.get('on')?.split(',') ?? [];
  const turnedOn = new Set();
  const turnedOff = new Set();
  let recorded;
  return async (kind, params) => {
    if (kind === 'setTool') {
      if (query.has('modesSaveError')) return failure('modesFailed', MODES_SAVE_ERROR);
      (params.on ? turnedOff : turnedOn).delete(params.tool);
      (params.on ? turnedOn : turnedOff).add(params.tool);
      setTimeout(() => globalThis.heres.onEvent({ type: 'modeChanged' }));
      return { ok: true, data: {} };
    }
    if (!MODES.includes(name)) return failure('invalidRequest', 'Invalid mode: expected engineering or product.');
    recorded ??= loadReplies(location, 'modes', fetch);
    const request = requestKey('mode', { mode: name });
    const reply = (await recorded).get(request) ?? failure('notRecorded', `No recorded reply for ${request}.`);
    if (!reply.ok) return reply;
    const missing = off.find((tool) => !reply.data.on.includes(tool));
    if (missing !== undefined) return failure('invalidRequest', `Invalid off: ${JSON.stringify(missing)} isn't a switch that's on in ${name} mode.`);
    const modesRequest = requestKey('modes', {});
    const modes = (await recorded).get(modesRequest) ?? failure('notRecorded', `No recorded reply for ${modesRequest}.`);
    if (!modes.ok) return modes;
    const { regions } = modes.data.modes.find((mode) => mode.id === name);
    const choices = { ...reply.data.choices };
    const switches = new Set(reply.data.on.filter((tool) => !off.includes(tool)));
    for (const tool of on) {
      const region = regions.find((entry) => entry.options?.includes(tool) || entry.tools?.some((candidate) => candidate.id === tool));
      if (region === undefined) return failure('invalidRequest', `Invalid on: ${JSON.stringify(tool)} isn't a tool.`);
      if (region.kind === 'choice') choices[region.id] = tool;
      else switches.add(tool);
    }
    for (const tool of turnedOn) switches.add(tool);
    for (const tool of turnedOff) switches.delete(tool);
    return { ok: true, data: { ...reply.data, choices, on: [...switches] } };
  };
}

// the default mode before any write, undefined for the fixture's: none on setup.html for ?reason=first or mode, the default reason,
// else ?defaultMode, or Engineering on setup.html
function mockDefaultMode(location, query) {
  const reason = location.pathname.endsWith('/setup.html') ? (query.get('reason') ?? 'first') : null;
  if (reason === 'first' || reason === 'mode') return null;
  return query.get('defaultMode') ?? (reason === null ? undefined : 'engineering');
}

// the modes fixture's Settings reply with the default and the tool values the writes stored in memory, each resolved against the reply's defaults
function mockModes(location, fetch, query, initialDefault) {
  let unreadable = query.has('modesError');
  let defaultMode = initialDefault;
  let changes = { engineering: {}, product: {} };
  let recorded;
  function resolved(data) {
    const modes = data.modes.map(({ id: mode, regions }) => {
      const stored = (id, fallback) => changes[mode][id] ?? fallback;
      const shown = regions.map(({ id, kind, value, options, tools }) => {
        if (kind === 'choice') return { id, kind, value: stored(id, value), options, customized: stored(id, value) !== value };
        const switches = tools.map((tool) => ({ id: tool.id, on: stored(tool.id, tool.on), customized: stored(tool.id, tool.on) !== tool.on }));
        return { id, kind, tools: switches };
      });
      const customized = shown.some((region) => region.customized || region.tools?.some((tool) => tool.customized));
      return { id: mode, customized, regions: shown };
    });
    return { defaultMode: defaultMode === undefined ? data.defaultMode : defaultMode, modes, costs: data.costs };
  }
  // a change's key and value as ToolCatalog.validate checks them, against the reply's regions
  function invalidChange(data, mode, key, value) {
    const regions = data.modes.find((entry) => entry.id === mode).regions;
    const choice = regions.find((entry) => entry.kind === 'choice' && entry.id === key);
    if (choice !== undefined) return choice.options.includes(value) ? null : `expected ${choice.options.join(', ')}`;
    if (!regions.some((entry) => entry.tools?.some((tool) => tool.id === key))) return "isn't a tool Heres knows";
    return typeof value === 'boolean' ? null : 'expected true or false';
  }
  return async (kind, params) => {
    if (kind !== 'modes' && query.has('modesSaveError')) return failure('modesFailed', MODES_SAVE_ERROR);
    if (kind === 'resetModes') {
      unreadable = false;
      defaultMode = null;
      changes = { engineering: {}, product: {} };
    }
    if (unreadable) return failure('modesFailed', MODES_ERROR);
    if (params.mode !== undefined && !MODES.includes(params.mode)) return failure('invalidRequest', 'Invalid mode: expected engineering or product.');
    recorded ??= loadReplies(location, 'modes', fetch);
    const request = requestKey('modes', {});
    const reply = (await recorded).get(request) ?? failure('notRecorded', `No recorded reply for ${request}.`);
    if (!reply.ok) return reply;
    if (kind === 'setTools') {
      for (const [key, value] of Object.entries(params.changes).sort(([a], [b]) => (a < b ? -1 : 1))) {
        const reason = invalidChange(reply.data, params.mode, key, value);
        if (reason !== null) return failure('invalidRequest', `Invalid changes.${key}: ${reason}.`);
      }
      changes[params.mode] = { ...changes[params.mode], ...params.changes };
    }
    if (kind === 'setDefaultMode') defaultMode = params.mode;
    if (kind === 'resetTools') changes[params.mode] = {};
    return { ok: true, data: resolved(reply.data) };
  };
}

// setup replies for ?git=missing|installing, ?location=translocated|readOnly, ?claude=<state>, ?updates=<eligibility> and ?claudeApp=notInstalled|elsewhere;
// connectClaude (?connectReply's outcome) and addToClaudeApp answer after a delay, and installGitTools makes git installing, then found 3 setups later
function mockSetup(query, connectDelay) {
  let git = query.get('git') ?? 'found';
  const location = query.get('location') ?? 'stable';
  const eligibility = query.get('updates') ?? 'canInstall';
  const claudeApp = ['notInstalled', 'elsewhere'].includes(query.get('claudeApp')) ? query.get('claudeApp') : 'ready';
  let automatic = true;
  let claude = query.get('claude') ?? 'notConnected';
  const connectReply = query.get('connectReply') ?? 'connected';
  let setupsSinceInstall = null;
  const claudeData = () => ({
    state: claude,
    version: claude === 'disabled' || claude === 'connected' ? CLAUDE_VERSION : null,
    message: claude === 'failed' ? CLAUDE_STATUS_ERROR : null,
    terminal: CLAUDE_TERMINAL,
    pasteMessage: PASTE_MESSAGE,
  });
  const setupData = () => ({
    git: { state: git, path: git === 'found' ? '/usr/bin/git' : null },
    location,
    helpers: MOCK_HELPERS,
    updates: { automatic, version: MOCK_VERSION, eligibility },
    claudeApp: { state: claudeApp },
    cloud: CLOUD_SETUP,
  });
  return async (kind, params) => {
    if (kind === 'setup') {
      if (setupsSinceInstall !== null && ++setupsSinceInstall === 3) {
        git = 'found';
        setupsSinceInstall = null;
      }
      return { ok: true, data: setupData() };
    }
    if (kind === 'setUpdateCheck') {
      if (query.has('updateCheckError')) return failure('settingsFailed', UPDATE_CHECK_ERROR);
      automatic = params.on;
      return { ok: true, data: setupData() };
    }
    if (kind === 'claudeStatus') return { ok: true, data: claudeData() };
    if (kind === 'installGitTools') {
      if (query.has('gitToolsError')) return failure('gitToolsFailed', GIT_TOOLS_ERROR);
      if (git !== 'found') {
        git = 'installing';
        setupsSinceInstall = 0;
      }
      return { ok: true, data: {} };
    }
    if (kind === 'addToClaudeApp') {
      if (claudeApp === 'notInstalled') return failure('claudeAppMissing', CLAUDE_APP_MISSING);
      if (claudeApp === 'elsewhere') return failure('notInApplications', NOT_IN_APPLICATIONS);
      await new Promise((done) => setTimeout(done, connectDelay));
      if (query.has('claudeAppError')) return failure('openFailed', CLAUDE_APP_ERROR);
      return { ok: true, data: {} };
    }
    if (location !== 'stable') return failure('cantConnectHere', CANT_CONNECT);
    if (claude === 'notFound') return failure('claudeNotFound', `Claude Code wasn't found at ${CLAUDE_CANDIDATES.join(', ')}.`);
    await new Promise((done) => setTimeout(done, connectDelay));
    if (connectReply === 'differentCommand') return failure('claudeFailed', DIFFERENT_COMMAND);
    if (connectReply === 'failed') return failure('claudeFailed', CONNECT_ERROR);
    if (connectReply !== 'cancelled') claude = 'connected';
    return { ok: true, data: { cancelled: connectReply === 'cancelled', status: claudeData() } };
  };
}

// ?sessions=<case> replies with sessions in the set's worktrees, timed before page load; one delay after the first request, x turns to working
function mockAgentStatus(query, worktrees, { agentDelay, now }) {
  const name = query.get('sessions');
  const second = () => Math.floor(now() / 1000) * 1000;
  const loaded = second();
  let changed = null;
  let scheduled = false;
  const time = (ms) => new Date(ms).toISOString().replace(/\.\d{3}Z$/, 'Z');
  const session = (worktree, state, sinceAgo, { atAgo = sinceAgo, task = null } = {}) => ({
    worktree,
    state,
    since: time(loaded - sinceAgo),
    at: time(loaded - atAgo),
    task,
  });
  return () => {
    if (name === null) return { ok: true, data: { sessions: [] } };
    if (!SESSION_CASES.includes(name)) return failure('invalidRequest', 'Invalid sessions: expected working, needsYou, done, idle, others or squashed.');
    if (!scheduled) {
      scheduled = true;
      setTimeout(() => {
        changed = second();
        globalThis.heres.onEvent({ type: 'agentStatus' });
      }, agentDelay);
    }
    const { shown, x, y, squashed } = worktrees;
    const inX =
      changed === null ? session(x, 'needsYou', 4 * MINUTE_MS) : { worktree: x, state: 'working', since: time(changed), at: time(changed), task: null };
    if (name === 'others') return { ok: true, data: { sessions: [inX, session(y, 'needsYou', 2 * MINUTE_MS)] } };
    const sessions = [
      session(shown, name === 'squashed' ? 'working' : name, 25 * MINUTE_MS, { atAgo: MINUTE_MS, task: SESSIONS_TASK }),
      inX,
      session(y, 'done', 60 * MINUTE_MS),
      session(y, 'done', 180 * MINUTE_MS),
    ];
    if (name === 'squashed') sessions.push(session(squashed, 'working', 10 * MINUTE_MS));
    return { ok: true, data: { sessions } };
  };
}

// ?activity=<seconds> replies with the time that many seconds before page load, else with null
function mockActivity(query, now) {
  const ago = query.get('activity');
  const loaded = Math.floor(now() / 1000);
  return () => {
    if (ago === null) return { ok: true, data: { lastActivity: null } };
    if (!/^\d+$/.test(ago)) return failure('invalidRequest', 'Invalid activity: expected whole seconds ago.');
    return { ok: true, data: { lastActivity: loaded - Number(ago) } };
  };
}

// each frame whose URL differs from its side's last loads one tick later at the URL's path, query and fragment, with the file the address names,
// or reaches the state ?previewState=<side>:failed or stopped names for its side; a side left out of the frames closes
// pin mode pins After's first h1 one tick later, ?previewSelection=<side>:<text> selects the text in that side's first h1 each time it loads,
// and pins are all found, 100 px apart in order, or with ?pinsMissing none are; `read` answers the page's other requests
function mockPreview(query, read) {
  const [stateSide, stateName] = query.get('previewState')?.split(':') ?? [];
  const [selectionSide, ...selected] = query.get('previewSelection')?.split(':') ?? [];
  const pinsMissing = query.has('pinsMissing');
  const last = new Map();
  const emit = (event) => setTimeout(() => globalThis.heres.onEvent(event));
  const mark = async (side, kind, quote = null) => {
    const heading = last.has(side) ? await mockHeading(new URL(last.get(side)), read) : null;
    if (heading !== null) emit({ type: 'previewMark', side, kind, quote: quote ?? heading.quote, rect: MOCK_MARK_RECT, element: heading.element });
  };
  return (kind, params) => {
    if (kind === 'previewPinMode') {
      if (params.on) mark('after', 'pin');
      return { ok: true, data: {} };
    }
    if (kind === 'previewPins') {
      const pins = params.pins.map((pin, index) => ({ key: pin.key, found: !pinsMissing, top: 100 * (index + 1) }));
      emit({ type: 'previewMark', side: params.side, kind: 'pins', pins });
      return { ok: true, data: {} };
    }
    if (stateName !== undefined && !PREVIEW_STATES.has(stateName)) return failure('invalidRequest', 'Invalid previewState: expected <side>:failed or stopped.');
    for (const side of [...last.keys()]) if (!params.frames.some((frame) => frame.side === side)) last.delete(side);
    for (const { side, url } of params.frames) {
      if (last.get(side) === url) continue;
      last.set(side, url);
      const { pathname, search, hash } = new URL(url);
      const address = `${pathname}${search}${hash}`;
      // the set with a server is a Next.js site, whose pages update themselves
      const loaded = { state: 'loaded', address, title: null, message: null, file: mockFile(url, address), updatesItself: url.startsWith('http') };
      const message = stateName === 'failed' ? PREVIEW_FAILED : null;
      const failed = { state: stateName, address: null, title: null, message, file: null, updatesItself: false };
      emit({ type: 'preview', side, ...(side === stateSide ? failed : loaded) });
      if (side === selectionSide && side !== stateSide) mark(side, 'selection', selected.join(':'));
    }
    return { ok: true, data: {} };
  };
}

// the file a version's page is served from; a server builds its pages from no one file, and a picture has none
function mockFile(url, address) {
  return url.startsWith('heres-site:') ? addressPath(address, mockRoot(new URL(url))) : null;
}

// the servers ?server's state finds; one that startServer starts is starting at the next lookup and runs from the second, and stopServer stops one
function mockServers(state, startReply) {
  let servers = structuredClone(SERVERS[state] ?? []);
  // the lookups since each started server's start, by its run's id
  const looked = new Map();
  const replace = (server, fields) => {
    servers = servers.map((candidate) => (candidate === server ? { ...server, ...fields } : candidate));
  };
  return {
    look() {
      if (state === 'failed') return failure('serversFailed', SERVERS_ERROR);
      if (state !== null && !Object.hasOwn(SERVERS, state)) {
        return failure('invalidRequest', `Invalid server: expected ${Object.keys(SERVERS).join(', ')} or failed.`);
      }
      for (const server of servers) {
        const id = server.run?.id;
        if (!looked.has(id)) continue;
        looked.set(id, looked.get(id) + 1);
        if (looked.get(id) !== 2) continue;
        const { place, html, instance } = [STARTABLE_WEB, STARTABLE_API][server.launch.entry];
        replace(server, { state: 'running', place, html, instance, run: { ...server.run, phase: 'running', output: server.run.output + LISTENING } });
      }
      return { ok: true, data: { servers: structuredClone(servers), problem: state === 'problem' ? LAUNCH_PROBLEM : null } };
    },
    start({ entry, command, folder }) {
      if (startReply !== null && !Object.hasOwn(START_REPLIES, startReply)) {
        return failure('invalidRequest', 'Invalid startServer: expected cancelled, launchChanged or portTaken.');
      }
      if (startReply !== null) return START_REPLIES[startReply]();
      const server = servers.find(({ launch }) => launch?.entry === entry && launch.command === command && launch.folder === folder);
      if (server === undefined) return failure('launchChanged', LAUNCH_CHANGED);
      if (state === 'missing') return failure('programMissing', PROGRAM_MISSING);
      const run = STARTED_RUNS[entry];
      looked.set(run.id, 0);
      replace(server, { ...NOT_RUNNING, run });
      return { ok: true, data: { started: true } };
    },
    stop({ id }) {
      const server = servers.find(({ run }) => run?.id === id);
      looked.delete(id);
      if (server !== undefined) replace(server, { ...NOT_RUNNING, run: null });
      return { ok: true, data: {} };
    },
  };
}

// the site's folder a preview URL's host names, hex-encoded after its version
function mockRoot(url) {
  const hex = url.hostname.split('.r')[1] ?? '';
  return new TextDecoder().decode(Uint8Array.from(hex.match(/../g) ?? [], (byte) => parseInt(byte, 16)));
}

// the first h1 of the page a preview URL shows, read at the URL's version, or a server page's fixed one, as the live page's script describes it; null
// without one and on a picture
async function mockHeading(url, read) {
  if (url.protocol.startsWith('http')) return SERVER_HEADING;
  if (url.protocol === 'heres-picture:') return null;
  const version = url.hostname.split('.r')[0];
  const path = addressPath(`${url.pathname}${url.search}`, mockRoot(url));
  const reply = await read('content', version.startsWith('w') ? { path } : { hash: version, path });
  if (!reply.ok || typeof reply.data.content !== 'string') return null;
  const source = new TextDecoder().decode(Uint8Array.from(atob(reply.data.content), (char) => char.charCodeAt(0)));
  const found = MOCK_HEADING.exec(source);
  if (found === null) return null;
  const html = found[0].replace(/\s+/g, ' ');
  return {
    quote: found[1].replace(/<[^>]*>/g, '').replace(/\s+/g, ' ').trim(),
    element: {
      tag: 'h1',
      index: 0,
      id: null,
      classes: null,
      path: 'body > h1:nth-of-type(1)',
      html: html.length > MOCK_ELEMENT_LIMIT ? `${html.slice(0, MOCK_ELEMENT_LIMIT - 1)}…` : html,
    },
  };
}

// the branch the target leaves checked out: a remote branch's local name drops its remote, the first component in mock mode
function mockSwitch({ target }, { failing, outcome }) {
  const created = target.remote === undefined ? `refs/heads/${target.create}` : target.remote.replace(/^refs\/remotes\/[^/]+\//, 'refs/heads/');
  const branch = target.branch ?? created;
  if (failing) return failure('gitFailed', switchError(branch.replace(/^refs\/heads\//, '')));
  if (outcome !== null && !Object.hasOwn(SWITCH_REPLIES, outcome)) {
    return failure('invalidRequest', 'Invalid switchReply: expected stashKept, pullFailed or hookFailed.');
  }
  return { ok: true, data: { switched: true, branch, ...(outcome === null ? {} : SWITCH_REPLIES[outcome]) } };
}

// Undo restores a stash when the Get back set one aside; a kept Get back's version before is recorded now; recorded replies stay as they were
function mockVersionAction(kind, { name }, { failing, outcome, now }) {
  if (!Object.hasOwn(GET_BACK_REPLIES, outcome)) return failure('invalidRequest', 'Invalid getBackReply: expected clean, stashed, kept or cancelled.');
  if (failing) return failure('gitFailed', kind === 'undoGetBack' && outcome === 'kept' ? KEPT_UNDO_ERROR : VERSION_ERRORS[kind]);
  if (kind === 'getBack') return { ok: true, data: { ...GET_BACK_REPLIES[outcome], ...(outcome === 'kept' && { before: Math.floor(now() / 1000) }) } };
  if (kind === 'undoGetBack') return { ok: true, data: { stash: outcome === 'clean' || outcome === 'kept' ? null : { restored: true } } };
  return { ok: true, data: { saved: 'mock-saved', name } };
}

// every item succeeds; a failing run fails its first worktree, else its first branch
function mockCleanUp({ worktrees, branches }, failing) {
  const failed = failing && worktrees.length === 0 ? 0 : -1;
  return {
    worktrees: worktrees.map(({ path }, index) => ({ path, error: failing && index === 0 ? removeError(path) : null })),
    branches: branches.map(({ name, tip }, index) => ({ name, tip, error: index === failed ? deleteError(name.replace(/^refs\/heads\//, '')) : null })),
  };
}

// mirrored to sessionStorage, when there is one, so prefs survive a reload of the page
function mockPrefs(set) {
  const key = `heres.mock.${set}.prefs`;
  const storage = globalThis.sessionStorage;
  // prefs stored before the window scope existed lack it
  const prefs = { global: {}, window: {}, repo: {}, ...JSON.parse(storage?.getItem(key) ?? 'null') };
  return {
    read: () => structuredClone(prefs),
    merge({ global, window, repo }) {
      Object.assign(prefs.global, global);
      Object.assign(prefs.window, window);
      Object.assign(prefs.repo, repo);
      storage?.setItem(key, JSON.stringify(prefs));
    },
  };
}

// the kind and params with keys sorted; null and undefined values count as absent, as they do in Swift
function requestKey(kind, params) {
  return `${kind} ${canonical(params ?? {})}`;
}

function canonical(value) {
  if (Array.isArray(value)) return `[${value.map(canonical).join(',')}]`;
  if (value === null || typeof value !== 'object') return JSON.stringify(value);
  const keys = Object.keys(value).filter((key) => value[key] != null).sort();
  return `{${keys.map((key) => `${JSON.stringify(key)}:${canonical(value[key])}`).join(',')}}`;
}

function failure(code, message) {
  return { ok: false, error: { code, message } };
}

function bridgeError(code, message) {
  return Object.assign(new Error(message), { code });
}
