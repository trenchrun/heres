import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  MODE_NAMES, TOOL_NAMES, actionTool, activeItems, commandTools, folderRefusal, hiddenInFolder, isActive, keyTool, offerText, parseModeReply,
  shownControls, targetTool, windowTools,
} from '../js/tools.js';
import { branchRows, labelRow } from '../js/branches.js';
import { commitMenu, detailsMenu, diffMenu, fileMenu, joinMenus, refMenu, unsavedMenu, worktreeMenu } from '../js/menus.js';
import { parseLog, parseRefs, parseRemotes, parseTracks, parseUpstreams, parseWorktrees } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';
import { WORDS } from '../js/words.js';

const git = WORDS.gitTerms;
const modes = loadFixtures('modes');
const engineeringReply = recorded(modes, 'mode', { mode: 'engineering' });
const productReply = recorded(modes, 'mode', { mode: 'product' });
const engineering = parseModeReply(engineeringReply);
const product = parseModeReply(productReply);
const everySwitch = {
  ...engineering,
  on: new Set([
    ...engineering.on, 'plainStatus', 'drafts', 'onlineDrafts', 'draftStatus', 'getLatest', 'taskCommits', 'plainReplies', 'versionNotes', 'sitePreview',
    'sitePictures', 'getBack', 'saveCopy', 'startPreview', 'keptVersions',
  ]),
};
const without = (...off) => ({ ...everySwitch, on: new Set([...everySwitch.on].filter((tool) => !off.includes(tool))) });
const hidden = (tools) => Object.entries(shownControls(tools)).filter(([, shown]) => !shown).map(([control]) => control);
const titles = (menu) => menu.items.map((item) => (item.separator ? '—' : item.copy ? '[Copy]' : item.title));

const scripted = loadFixtures();
const root = '/fixtures/scripted';
const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
const commit = commits.find((candidate) => candidate.subject === 'Rename util');
const { overview } = recorded(scripted, 'worktrees', { full: true });
const removable = overview.worktrees.find((entry) => entry.hints.some((hint) => hint.kind === 'remove'));
const refsReply = recorded(scripted, 'refs');
const { refs, head } = parseRefs(refsReply);
const rows = branchRows({
  refs,
  head,
  upstreams: parseUpstreams(refsReply),
  tracks: parseTracks(recorded(scripted, 'tracks')),
  remotes: parseRemotes(refsReply),
  worktrees: parseWorktrees(refsReply),
  root,
  busy: null,
}, git);
const labelMenu = (ref, text) => refMenu({ ref, text }, { row: labelRow(ref, rows), busy: null }, git);
const commitPlace = { kind: 'commit', hash: commit.hash, parent: commit.parents[0], firstParent: commit.parents[0] };
const diffFile = { path: 'src/app/main.txt', oldPath: null };
const otherWorktreeMenu = () =>
  worktreeMenu(removable, { root, baseName: 'origin/main', count: 2, hints: removable.hints, agentSession: false, busy: null }, git);

test('parseModeReply reads the fixture\'s Engineering reply: every switch on and each region\'s one tool chosen', () => {
  assert.deepEqual(engineering, {
    mode: 'engineering',
    own: false,
    choices: { changes: 'lineDiff', details: 'commitPane', history: 'laneGraph', words: 'gitTerms' },
    on: new Set([
      'cleanUp', 'cloudSend', 'fetch', 'newBranch', 'notes', 'pull', 'ranges', 'reviews', 'selection', 'status', 'switch', 'uncommitted', 'worktrees',
    ]),
    error: null,
    messageInstructions: null,
  });
});

test('parseModeReply reads the fixture\'s Product reply', () => {
  assert.deepEqual(product, {
    mode: 'product',
    own: true,
    choices: { changes: 'whatChanged', details: 'timelineCard', history: 'timeline', words: 'plainWords' },
    on: new Set([
      'cloudSend', 'draftStatus', 'drafts', 'getBack', 'getLatest', 'imageCompare', 'keptVersions', 'notebookView', 'notes', 'onlineDrafts', 'pdfView',
      'plainReplies', 'plainStatus', 'quickLook', 'readingView', 'renderedMarkdown', 'reviews', 'saveCopy', 'screenshots', 'settingsView', 'shownText',
      'sitePictures', 'sitePreview', 'slidesView', 'spreadsheetView', 'startPreview', 'svgCompare', 'tableView', 'taskCommits', 'translationsView', 'unsaved',
      'versionNotes', 'wordView',
    ]),
    error: null,
    messageInstructions: 'The user asks for replies in plain words, without code, file names or git terms. '
      + 'The user asks you to commit the changes.',
  });
});

test('parseModeReply keeps an unreadable modes file\'s error', () => {
  const message = 'Invalid defaultMode in /x/modes.json: expected engineering or product.';

  assert.equal(parseModeReply({ ...engineeringReply, error: message }).error, message);
});

for (const [name, data, message] of [
  ['a reply that is not an object', null, /parseModeReply: expected the reply to be an object, got null/],
  ['an array reply', [], /parseModeReply: expected the reply to be an object/],
  ['an unknown mode', { ...engineeringReply, mode: 'design' }, /expected mode to be engineering or product, got "design"/],
  ['a mode inherited from Object', { ...engineeringReply, mode: 'toString' }, /expected mode to be engineering or product/],
  ['an own that is not a boolean', { ...engineeringReply, own: 'yes' }, /expected own to be true or false, got "yes"/],
  ['choices that are an array', { ...engineeringReply, choices: ['lineDiff'] }, /expected choices to be an object of tool ids/],
  ['a choice that is not a string', { ...engineeringReply, choices: { changes: 3 } }, /expected choices to be an object of tool ids, got \{"changes":3\}/],
  ['on that is not an array', { ...engineeringReply, on: 'fetch' }, /expected on to be an array of tool ids, got "fetch"/],
  ['on holding a number', { ...engineeringReply, on: ['fetch', 1] }, /expected on to be an array of tool ids/],
  ['an error that is a number', { ...engineeringReply, error: 1 }, /expected error to be a message or null, got 1/],
  ['a missing error', { ...engineeringReply, error: undefined }, /expected error to be a message or null, got undefined/],
  ['message instructions that are a number', { ...engineeringReply, messageInstructions: 2 }, /expected messageInstructions to be a text or null, got 2/],
]) {
  test(`parseModeReply rejects ${name}, naming the field`, () => {
    assert.throws(() => parseModeReply(data), message);
  });
}

test('isActive is true for a switch that is on and a chosen choice tool, and false for a switch that is off', () => {
  assert.deepEqual([isActive(product, 'notes'), isActive(product, 'whatChanged'), isActive(product, 'ranges')], [true, true, false]);
});

for (const [id, history, active] of [
  ['unsaved', 'timeline', true],
  ['unsaved', 'laneGraph', false],
  ['timelineCard', 'timeline', true],
  ['timelineCard', 'laneGraph', false],
  ['onlineDrafts', 'timeline', true],
  ['onlineDrafts', 'laneGraph', false],
  ['draftStatus', 'timeline', true],
  ['draftStatus', 'laneGraph', false],
]) {
  test(`isActive counts ${id} ${active ? 'with' : 'only with the timeline, not with'} the ${history === 'timeline' ? 'timeline' : 'lane graph'}`, () => {
    const tools = { ...engineering, choices: { ...engineering.choices, history, details: 'timelineCard' }, on: new Set(['unsaved', 'onlineDrafts', 'draftStatus']) };

    assert.equal(isActive(tools, id), active);
  });
}

test('Engineering\'s defaults show every control but the drafts switcher, the plain status, Get Latest, the Website toggle and Heres\' versions, '
  + 'whose tools it has off', () => {
  assert.deepEqual(hidden(engineering), ['draftSwitcher', 'plainStatus', 'getLatest', 'websiteToggle', 'keptVersions', 'keepOffer']);
});

test('Status and Plain status both on show the status badge and the plain status', () => {
  assert.deepEqual(hidden(everySwitch), []);
});

for (const [tool, controls] of [
  ['uncommitted', ['uncommittedToggle']],
  ['worktrees', ['worktreeSwitcher']],
  ['drafts', ['draftSwitcher']],
  ['ranges', ['rangeControl', 'reviewWork']],
  ['status', ['agentStatus']],
  ['plainStatus', ['plainStatus']],
  ['notes', ['notes']],
  ['selection', []],
  ['reviews', ['comments']],
  ['taskCommits', []],
  ['plainReplies', []],
  ['versionNotes', []],
  ['fetch', ['fetch']],
  ['pull', ['pull']],
  ['getLatest', ['getLatest']],
  ['switch', ['switching']],
  ['newBranch', ['newBranch']],
  ['cleanUp', ['cleanUp', 'removeWorktree']],
  ['sitePreview', ['websiteToggle']],
  ['sitePictures', []],
  ['keptVersions', ['keptVersions', 'keepOffer']],
]) {
  test(`${tool} off hides exactly ${controls.length === 0 ? 'no control' : controls.join(' and ')}`, () => {
    assert.deepEqual(hidden(without(tool)), controls);
  });
}

test('Worktrees and Drafts both off leave the timeline\'s track headers plain', () => {
  assert.deepEqual(hidden(without('worktrees', 'drafts')), ['worktreeSwitcher', 'draftSwitcher', 'openFolders']);
});

test('Switch and New Branch both off leave the branch name without its popover', () => {
  assert.deepEqual(hidden(without('switch', 'newBranch')), ['switching', 'newBranch', 'branchPopover']);
});

test('Product\'s defaults hide the controls of the tools it has off, and the files pane What changed replaces', () => {
  assert.deepEqual(hidden(product), [
    'laneGraphControls',
    'worktreeSwitcher',
    'agentStatus',
    'rangeControl',
    'uncommittedToggle',
    'fetch',
    'pull',
    'switching',
    'newBranch',
    'branchPopover',
    'cleanUp',
    'reviewWork',
    'removeWorktree',
    'filesPane',
  ]);
});

test('the lane graph\'s controls show with the lane graph and hide with the timeline', () => {
  const timeline = { ...engineering, choices: { ...engineering.choices, history: 'timeline' } };

  assert.deepEqual([shownControls(engineering).laneGraphControls, shownControls(timeline).laneGraphControls], [true, false]);
});

test('What changed hides exactly the files pane, which the line diff shows', () => {
  const whatChanged = { ...everySwitch, choices: { ...everySwitch.choices, changes: 'whatChanged' } };

  assert.deepEqual([hidden(whatChanged), shownControls(everySwitch).filesPane], [['filesPane'], true]);
});

test('commandTools gives Toggle Side-by-Side Diff both Changes tools', () => {
  assert.deepEqual(commandTools('toggleDiffLayout'), ['lineDiff', 'whatChanged']);
});

for (const [name, tools] of [
  ['toggleUncommitted', ['uncommitted']],
  ['focusSearch', ['laneGraph']],
  ['fetch', ['fetch']],
  ['pull', ['pull']],
  ['getLatest', ['getLatest']],
  ['cleanUp', ['cleanUp']],
  ['switchBranch', ['switch']],
  ['newBranch', ['newBranch']],
  ['sendSelection', ['selection']],
  ['nextNote', ['notes']],
  ['previousNote', ['notes']],
  ['addComment', ['reviews']],
  ['sendReview', ['reviews']],
  ['copyMessage', ['reviews']],
  ['nextComment', ['reviews']],
  ['previousComment', ['reviews']],
  ['toggleWebsite', ['sitePreview']],
]) {
  test(`commandTools gives ${name} its one tool`, () => {
    assert.deepEqual(commandTools(name), tools);
  });
}

test('commandTools gives null for a command every mode keeps', () => {
  assert.equal(commandTools('refresh'), null);
});

test('actionTool gives each menu action kind its tools, the uncommitted kind both Uncommitted and Unsaved changes, none for copying, links, Finder', () => {
  const kinds = ['switch', 'work', 'uncommitted', 'remove', 'send', 'sendSelection', 'addComment', 'commentFile', 'sendReview', 'switchBranch', 'newBranch'];

  assert.deepEqual(Object.fromEntries([...kinds, 'copy', 'link', 'reveal'].map((kind) => [kind, actionTool({ kind })])), {
    switch: ['worktrees', 'drafts'],
    work: ['ranges'],
    uncommitted: ['uncommitted', 'unsaved'],
    remove: ['cleanUp'],
    send: ['selection'],
    sendSelection: ['selection'],
    addComment: ['reviews'],
    commentFile: ['reviews'],
    sendReview: ['reviews'],
    switchBranch: ['switch'],
    newBranch: ['newBranch'],
    copy: null,
    link: null,
    reveal: null,
  });
});

test('actionTool covers every action kind the menus emit', () => {
  const menus = [
    otherWorktreeMenu(),
    worktreeMenu(
      { ...removable, prunable: false },
      { root, baseName: 'origin/main', count: 2, hints: [{ kind: 'unlock', command: 'git worktree unlock' }] },
      git,
    ),
    commitMenu(commit, git),
    labelMenu('refs/heads/b', 'b'),
    labelMenu('refs/remotes/origin/remote-only', 'origin/remote-only'),
    diffMenu({ place: commitPlace, file: diffFile, lines: [], column: null, hasText: true, drafts: 1 }),
    fileMenu(diffFile, { place: commitPlace, drafts: 1 }),
    detailsMenu({ place: { kind: 'uncommitted' }, commit: null, hasText: false }, git),
  ];
  const kinds = new Set(menus.flatMap((menu) => [...menu.actions.values()].filter((action) => action !== null).map((action) => action.kind)));

  assert.deepEqual([...kinds].sort(), ['addComment', 'commentFile', 'copy', 'getBack', 'link', 'newBranch', 'remove', 'reveal', 'saveCopy', 'send',
    'sendReview', 'sendSelection', 'switch', 'switchBranch', 'uncommitted', 'work']);
  for (const kind of kinds) assert.doesNotThrow(() => actionTool({ kind }), kind);
});

test('actionTool throws naming a kind it doesn\'t know', () => {
  assert.throws(() => actionTool({ kind: 'merge' }), /actionTool: no tool for the menu action kind "merge"/);
});

test('activeItems with every switch on keeps every item of a joined menu', () => {
  const menu = joinMenus(labelMenu('refs/heads/b', 'b'), commitMenu(commit, git));

  assert.deepEqual(activeItems(menu, everySwitch), menu);
});

test('activeItems on Engineering\'s defaults drops a commit\'s Restore and Save, which are off', () => {
  assert.deepEqual(titles(activeItems(commitMenu(commit, git), engineering)), [
    'Send Commit to Agent',
    '—',
    'New Branch from Here…',
    '—',
    'Copy Hash',
    'Copy Subject',
    'Copy Link',
  ]);
});

test('activeItems on Product\'s defaults drops a commit\'s Send and New Branch with the separator after Send', () => {
  const menu = activeItems(commitMenu(commit, git), product);

  assert.deepEqual(
    { titles: titles(menu), ids: [...menu.actions.keys()] },
    {
      titles: ['Restore Files from This Commit…', 'Save Commit as Zip…', '—', 'Copy Hash', 'Copy Subject', 'Copy Link'],
      ids: ['get-back', 'save-copy', 'copy-hash', 'copy-subject', 'copy-link'],
    },
  );
});

test('activeItems drops Get back and Save a copy each while its tool is off', () => {
  const kept = (tools) => [...activeItems(commitMenu(commit, git), tools).actions.keys()].filter((id) => id === 'get-back' || id === 'save-copy');

  assert.deepEqual([kept(without('getBack')), kept(without('saveCopy')), kept(without('getBack', 'saveCopy'))], [['save-copy'], ['get-back'], []]);
});

test('activeItems keeps Show Uncommitted Changes with Unsaved changes and the timeline, and drops it with Unsaved changes and the lane graph', () => {
  const unsaved = { ...without('uncommitted'), on: new Set([...without('uncommitted').on, 'unsaved']) };
  const timeline = { ...unsaved, choices: { ...unsaved.choices, history: 'timeline' } };
  const shows = (tools) => titles(activeItems(otherWorktreeMenu(), tools)).includes('Show Uncommitted Changes');

  assert.deepEqual([shows(timeline), shows(unsaved)], [true, false]);
});

test('activeItems on Product\'s defaults drops another worktree\'s Review Work and Remove Worktree… with the separator before it', () => {
  assert.deepEqual(titles(activeItems(otherWorktreeMenu(), product)), [
    'Switch to Worktree',
    'Show Uncommitted Changes',
    '—',
    'Copy Path',
    'Copy Branch Name',
    'Reveal in Finder',
  ]);
});

test('activeItems on Product\'s defaults drops a branch label\'s Switch items, leaving Copy Name', () => {
  assert.deepEqual(titles(activeItems(labelMenu('refs/heads/b', 'b'), product)), ['Copy Name']);
});

test('activeItems on Product\'s defaults drops the diff\'s Send, keeping Comment, Send Review and Copy', () => {
  const menu = diffMenu({ place: commitPlace, file: diffFile, lines: [], column: null, hasText: true, drafts: 1 });

  assert.deepEqual(titles(activeItems(menu, product)), ['Comment on File', 'Send Review to Agent', '—', '[Copy]', 'Copy Link to File', 'Copy Path']);
});

test('activeItems keeps another worktree\'s Switch to Worktree with Drafts alone', () => {
  assert.equal(titles(activeItems(otherWorktreeMenu(), without('worktrees')))[0], 'Switch to Worktree');
});

test('activeItems with Pull off drops Switch and Pull, keeping Switch', () => {
  assert.deepEqual(titles(activeItems(labelMenu('refs/heads/b', 'b'), without('pull'))), ['Switch to b', '—', 'Copy Name']);
});

test('activeItems with Reviews off drops a file\'s Comment and Send Review', () => {
  assert.deepEqual(titles(activeItems(fileMenu(diffFile, { place: commitPlace, drafts: 1 }), without('reviews'))), [
    'Send File to Agent',
    '—',
    'Copy Path',
    'Copy Link to File',
  ]);
});

test('MODE_NAMES and TOOL_NAMES name every mode, region and tool id in the modes fixture', () => {
  const { modes: listed } = recorded(modes, 'modes');
  const ids = new Set([...Object.keys(engineering.choices), ...Object.values(engineering.choices), ...engineering.on]);
  for (const mode of listed) {
    for (const region of mode.regions) {
      ids.add(region.id);
      for (const id of region.options ?? region.tools.map((tool) => tool.id)) ids.add(id);
    }
  }

  assert.deepEqual(listed.map((mode) => MODE_NAMES[mode.id]), ['Engineering', 'Product']);
  assert.deepEqual([...ids].filter((id) => typeof TOOL_NAMES[id] !== 'string'), []);
});

const hash = '16c33b17543517e10cdb58d18be3b1380048dcf5';
const base = '78981922613b2afb6025042ff6bd878ac1994e85';

for (const [name, target, tool] of [
  ['a commit', { commit: hash }, null],
  ['a commit with a file and lines', { commit: hash, file: 'src/util.txt', lines: { side: 'new', start: 3, end: 5 } }, null],
  ['a commit with a base', { commit: hash, base }, 'ranges'],
  ['an uncommitted target with a base', { uncommitted: true, base }, 'ranges'],
  ['an uncommitted target without a base', { uncommitted: true, file: 'src/util.txt' }, 'uncommitted'],
  ['a note set', { notes: { version: 1, notes: [{ commit: hash, text: 'Here.' }] } }, 'notes'],
  ['nothing to show', {}, null],
]) {
  test(`targetTool needs ${tool ?? 'no switch'} for ${name}`, () => {
    assert.equal(targetTool(target, engineering), tool);
  });
}

for (const [uncommitted, unsaved, history, tool] of [
  [true, true, 'timeline', 'uncommitted'],
  [true, false, 'timeline', 'uncommitted'],
  [false, true, 'timeline', 'unsaved'],
  [false, false, 'timeline', 'unsaved'],
  [true, true, 'laneGraph', 'uncommitted'],
  [true, false, 'laneGraph', 'uncommitted'],
  [false, true, 'laneGraph', 'uncommitted'],
  [false, false, 'laneGraph', 'uncommitted'],
]) {
  const on = [uncommitted && 'Uncommitted', unsaved && 'Unsaved changes'].filter(Boolean).join(' and ') || 'neither switch';
  test(`targetTool needs ${tool} for an uncommitted target with ${on} on and the ${history === 'timeline' ? 'timeline' : 'lane graph'}`, () => {
    const switches = new Set([uncommitted && 'uncommitted', unsaved && 'unsaved'].filter(Boolean));
    const tools = { ...engineering, choices: { ...engineering.choices, history }, on: switches };

    assert.equal(targetTool({ uncommitted: true }, tools), tool);
  });
}

test('targetTool on Product\'s defaults needs Unsaved changes, which is on, for an uncommitted target', () => {
  assert.deepEqual([targetTool({ uncommitted: true }, product), isActive(product, 'unsaved')], ['unsaved', true]);
});

test('keyTool needs Send Selection for ⌘↩ and Reviews for ⇧⌘↩', () => {
  assert.deepEqual([keyTool({ shift: false }), keyTool({ shift: true })], ['selection', 'reviews']);
});

for (const [arrived, tool, mode, text] of [
  ['notes', 'notes', 'product', 'Notes from your agent, but Notes is off in Product mode.'],
  ['range', 'ranges', 'product', 'A range of commits, but Ranges is off in Product mode.'],
  ['uncommitted', 'uncommitted', 'engineering', 'The uncommitted changes, but Uncommitted is off in Engineering mode.'],
  ['replies', 'reviews', 'engineering', 'Replies from your agent, but Reviews is off in Engineering mode.'],
  ['selection', 'selection', 'product', '⌘↩ to send a selection, but Send Selection is off in Product mode.'],
  ['review', 'reviews', 'engineering', '⇧⌘↩ to send a review, but Reviews is off in Engineering mode.'],
]) {
  test(`offerText says what ${arrived} needs in ${MODE_NAMES[mode]} mode`, () => {
    assert.deepEqual(offerText({ arrived, tool, mode }, git), { text, turnOn: `Turn On ${TOOL_NAMES[tool]}` });
  });
}

test('offerText names what arrived in plain words, and the tool as Settings names it', () => {
  assert.deepEqual(offerText({ arrived: 'range', tool: 'ranges', mode: 'product' }, WORDS.plainWords), {
    text: 'Some versions to review, but Ranges is off in Product mode.',
    turnOn: 'Turn On Ranges',
  });
});

test('offerText throws naming an arrival it doesn\'t know', () => {
  assert.throws(() => offerText({ arrived: 'links', tool: 'notes', mode: 'product' }, git), /offerText: no text for the arrival "links"/);
});

test('the unsaved card\'s Keep Versions of This Folder… shows only while Heres\' versions is on', () => {
  const menu = unsavedMenu({ keeps: false }, git);

  assert.deepEqual([titles(activeItems(menu, everySwitch)), titles(activeItems(menu, without('keptVersions')))], [['Keep Versions of This Folder…'], []]);
});

const FOLDER_HIDDEN = [
  'laneGraph', 'fetch', 'pull', 'getLatest', 'switch', 'newBranch', 'cleanUp', 'worktrees', 'drafts', 'onlineDrafts', 'draftStatus', 'ranges',
  'cloudSend',
];

for (const tool of FOLDER_HIDDEN) {
  test(`a folder's history hides ${tool}`, () => {
    assert.equal(hiddenInFolder(tool), true);
  });
}

test('a folder\'s history keeps the tools that need no branches, remotes or worktrees', () => {
  const kept = Object.keys(TOOL_NAMES).filter((tool) => !FOLDER_HIDDEN.includes(tool));

  assert.deepEqual(kept.filter(hiddenInFolder), []);
});

test('a repository\'s window keeps the mode\'s tools', () => {
  assert.deepEqual([windowTools(everySwitch, 'git'), hidden(windowTools(everySwitch, 'git'))], [everySwitch, []]);
});

test('a folder\'s history turns off each tool it hides, with the branch and the status bar\'s sync controls, and keeps the others', () => {
  const tools = windowTools(everySwitch, 'heres');

  assert.deepEqual(FOLDER_HIDDEN.filter((tool) => isActive(tools, tool)), []);
  assert.deepEqual(hidden(tools), [
    'laneGraphControls', 'worktreeSwitcher', 'draftSwitcher', 'openFolders', 'rangeControl', 'fetch', 'pull', 'getLatest', 'switching', 'newBranch',
    'branchPopover', 'cleanUp', 'reviewWork', 'removeWorktree', 'keepOffer', 'branch',
  ]);
});

test('Engineering\'s lane graph choice yields the timeline for a folder\'s history, which shows its versions with Heres\' versions off', () => {
  const tools = windowTools(engineering, 'heres');

  assert.deepEqual(
    ['timeline', 'laneGraph', 'keptVersions', 'gitTerms', 'uncommitted', 'unsaved'].map((tool) => isActive(tools, tool)),
    [true, false, true, true, true, false],
  );
});

test('Product mode in a folder\'s history keeps its unsaved card, timeline card, comments, Get back and Save a copy', () => {
  const tools = windowTools(product, 'heres');

  assert.deepEqual(['unsaved', 'timelineCard', 'reviews', 'notes', 'getBack', 'saveCopy'].filter((tool) => !isActive(tools, tool)), []);
});

test('a folder\'s history leaves menu items and commands of the tools it hides out, as an off switch does', () => {
  const tools = windowTools(everySwitch, 'heres');
  const ids = [...activeItems(commitMenu(commit, git), tools).actions.keys()];

  assert.deepEqual([ids.includes('new-branch'), ids.includes('get-back'), ids.includes('save-copy')], [false, true, true]);
  assert.deepEqual(titles(activeItems(labelMenu('refs/heads/b', 'b'), tools)), ['Copy Name']);
  const commands = ['fetch', 'pull', 'getLatest', 'cleanUp', 'switchBranch', 'newBranch', 'focusSearch'];
  assert.deepEqual(commands.filter((name) => commandTools(name).some((tool) => isActive(tools, tool))), []);
});

test('folderRefusal says what arrived needs Git, which the folder doesn\'t use, in both vocabularies', () => {
  assert.deepEqual(
    [git, WORDS.plainWords].map((words) => folderRefusal({ arrived: 'range', tool: 'ranges' }, words)),
    [
      'A range of commits, but this folder doesn\'t use Git, which Ranges needs.',
      'Some versions to review, but this folder doesn\'t use Git, which Ranges needs.',
    ],
  );
});
