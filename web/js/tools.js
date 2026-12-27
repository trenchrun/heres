/** The modes' tools on the page: their names, the `mode` reply, the controls and actions each tool owns, and what needs a tool that's off. */

/**
 * @typedef {{ mode: string, own: boolean, choices: Record<string, string>, on: Set<string>, error: string|null, messageInstructions: string|null,
 *   folder?: boolean }} Tools
 */

/** The modes' names, by id. */
export const MODE_NAMES = { engineering: 'Engineering', product: 'Product' };

/** Each region's and tool's name, by id, as offers and Settings show it. */
export const TOOL_NAMES = {
  words: 'Words',
  gitTerms: 'Git terms',
  plainWords: 'Plain words',
  history: 'History',
  laneGraph: 'Lane graph',
  timeline: 'Timeline',
  details: 'Details',
  commitPane: 'Commit pane',
  timelineCard: 'Timeline card',
  changes: 'Changes',
  lineDiff: 'Files and line diff',
  whatChanged: 'What changed',
  fileViews: 'File views',
  renderedMarkdown: 'Rendered Markdown',
  readingView: 'Reading view',
  imageCompare: 'Image compare',
  svgCompare: 'SVG compare',
  tableView: 'Table view',
  spreadsheetView: 'Spreadsheet view',
  settingsView: 'Settings view',
  notebookView: 'Notebook view',
  wordView: 'Word view',
  pdfView: 'PDF view',
  slidesView: 'Slides view',
  shownText: 'Shown text',
  translationsView: 'Translations view',
  quickLook: 'Quick Look',
  sitePreview: 'Website preview',
  sitePictures: 'Version pictures',
  workingState: 'Working state',
  uncommitted: 'Uncommitted',
  unsaved: 'Unsaved changes',
  keptVersions: 'Heres\' versions',
  worktrees: 'Worktrees',
  drafts: 'Drafts',
  onlineDrafts: 'Online drafts',
  draftStatus: 'Draft status',
  ranges: 'Ranges',
  agent: 'Agent',
  status: 'Status',
  plainStatus: 'Plain status',
  notes: 'Notes',
  selection: 'Send Selection',
  reviews: 'Reviews',
  cloudSend: 'Cloud sessions',
  screenshots: 'Screenshots',
  taskCommits: 'Task commits',
  plainReplies: 'Plain replies',
  versionNotes: 'Version notes',
  actions: 'Actions',
  fetch: 'Fetch',
  pull: 'Pull',
  getLatest: 'Get latest',
  switch: 'Switch',
  newBranch: 'New Branch',
  cleanUp: 'Remove and Clean Up',
  getBack: 'Get this version back',
  saveCopy: 'Save a copy',
  startPreview: 'Start Preview',
};

// menus.js's action kinds and the switches any of which shows each; null for the ones every mode keeps
const ACTION_TOOLS = {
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
  getBack: ['getBack'],
  saveCopy: ['saveCopy'],
  keepVersions: ['keptVersions'],
  copy: null,
  link: null,
  reveal: null,
};
// the menu commands and the tools any of which lets each act; the commands every mode keeps aren't listed
const COMMAND_TOOLS = {
  toggleUncommitted: ['uncommitted'],
  focusSearch: ['laneGraph'],
  toggleDiffLayout: ['lineDiff', 'whatChanged'],
  toggleWebsite: ['sitePreview'],
  fetch: ['fetch'],
  pull: ['pull'],
  getLatest: ['getLatest'],
  cleanUp: ['cleanUp'],
  switchBranch: ['switch'],
  newBranch: ['newBranch'],
  sendSelection: ['selection'],
  nextNote: ['notes'],
  previousNote: ['notes'],
  addComment: ['reviews'],
  sendReview: ['reviews'],
  copyMessage: ['reviews'],
  nextComment: ['reviews'],
  previousComment: ['reviews'],
};
// the tools that take effect only while the timeline is chosen
const TIMELINE_ONLY = new Set(['unsaved', 'timelineCard', 'onlineDrafts', 'draftStatus']);
// the tools that need branches, remotes, worktrees or cloud sessions, which a folder's history doesn't have
const FOLDER_HIDDEN = new Set([
  'laneGraph', 'fetch', 'pull', 'getLatest', 'switch', 'newBranch', 'cleanUp', 'worktrees', 'drafts', 'onlineDrafts', 'draftStatus', 'ranges',
  'cloudSend',
]);

/** Checks the `mode` reply; throws naming the first field that isn't as expected. */
export function parseModeReply(data) {
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { mode, own, choices, on, error, messageInstructions } = data;
  if (!Object.hasOwn(MODE_NAMES, mode)) throw malformed('mode', Object.keys(MODE_NAMES).join(' or '), mode);
  if (typeof own !== 'boolean') throw malformed('own', 'true or false', own);
  if (!isObject(choices) || !Object.values(choices).every((tool) => typeof tool === 'string')) {
    throw malformed('choices', 'an object of tool ids', choices);
  }
  if (!Array.isArray(on) || !on.every((tool) => typeof tool === 'string')) throw malformed('on', 'an array of tool ids', on);
  if (error !== null && typeof error !== 'string') throw malformed('error', 'a message or null', error);
  if (messageInstructions !== null && typeof messageInstructions !== 'string') {
    throw malformed('messageInstructions', 'a text or null', messageInstructions);
  }
  return { mode, own, choices: { ...choices }, on: new Set(on), error, messageInstructions };
}

/** Whether a folder's history hides a tool, as an off switch hides it. */
export function hiddenInFolder(tool) {
  return FOLDER_HIDDEN.has(tool);
}

/** The tools a window uses: the mode's for a repository; for a folder's history (`heres`), the timeline and Heres' versions, without the tools it hides. */
export function windowTools(tools, history) {
  if (history !== 'heres') return tools;
  const on = new Set([...tools.on].filter((tool) => !hiddenInFolder(tool)));
  on.add('keptVersions');
  return { ...tools, choices: { ...tools.choices, history: 'timeline' }, on, folder: true };
}

/** Whether a switch is on or a choice tool is chosen; the tools that need the timeline count only while it's chosen. */
export function isActive(tools, id) {
  if (TIMELINE_ONLY.has(id) && tools.choices.history !== 'timeline') return false;
  return tools.on.has(id) || Object.values(tools.choices).includes(id);
}

/** The window's controls each shown or not: `branchPopover` false leaves the branch's name alone, `branch` false hides it, `openFolders` opens folders. */
export function shownControls(tools) {
  const on = (id) => isActive(tools, id);
  const folder = tools.folder === true;
  return {
    laneGraphControls: on('laneGraph'),
    worktreeSwitcher: on('worktrees'),
    draftSwitcher: on('drafts'),
    openFolders: on('worktrees') || on('drafts'),
    agentStatus: on('status'),
    plainStatus: on('plainStatus'),
    rangeControl: on('ranges'),
    uncommittedToggle: on('uncommitted'),
    notes: on('notes'),
    comments: on('reviews'),
    fetch: on('fetch'),
    pull: on('pull'),
    getLatest: on('getLatest'),
    switching: on('switch'),
    newBranch: on('newBranch'),
    branchPopover: on('switch') || on('newBranch'),
    cleanUp: on('cleanUp'),
    reviewWork: on('ranges'),
    removeWorktree: on('cleanUp'),
    filesPane: !on('whatChanged'),
    websiteToggle: on('sitePreview'),
    keptVersions: on('keptVersions'),
    keepOffer: on('keptVersions') && !folder,
    branch: !folder,
  };
}

/** The tools any of which lets a menu command act, or null for one every mode keeps. */
export function commandTools(name) {
  return Object.hasOwn(COMMAND_TOOLS, name) ? COMMAND_TOOLS[name] : null;
}

/** The tools a context-menu action belongs to, any of which shows it; null for the actions every mode keeps; throws for a kind it doesn't know. */
export function actionTool(action) {
  if (!Object.hasOwn(ACTION_TOOLS, action.kind)) throw new Error(`actionTool: no tool for the menu action kind ${JSON.stringify(action.kind)}`);
  return ACTION_TOOLS[action.kind];
}

/** The menu with only the items whose actions' tools are active, a Switch and Pull also needing `pull`, and no separator left at an end or doubled. */
export function activeItems({ items, actions }, tools) {
  const kept = items.filter((item) => {
    const action = item.id === undefined ? null : actions.get(item.id);
    if (action == null) return true;
    const owners = actionTool(action);
    if (owners !== null && !owners.some((tool) => isActive(tools, tool))) return false;
    return !(action.kind === 'switchBranch' && action.pull && !isActive(tools, 'pull'));
  });
  const tidy = kept.filter((item, index) => !item.separator || (index > 0 && index < kept.length - 1 && !kept[index + 1].separator));
  const shown = tidy[0]?.separator ? tidy.slice(1) : tidy;
  const ids = new Set(shown.map((item) => item.id).filter((id) => id !== undefined));
  return { items: shown, actions: new Map([...actions].filter(([id]) => ids.has(id))) };
}

/** The switch a target needs: notes, ranges with a base; uncommitted for an uncommitted one, or unsaved while that's off and the timeline chosen; else null. */
export function targetTool(target, tools) {
  if (target.notes !== undefined) return 'notes';
  if (target.base !== undefined) return 'ranges';
  if (target.uncommitted !== true) return null;
  return !isActive(tools, 'uncommitted') && tools.choices.history === 'timeline' ? 'unsaved' : 'uncommitted';
}

/** The switch ⌘↩ or ⇧⌘↩ needs. */
export function keyTool({ shift }) {
  return shift ? 'reviews' : 'selection';
}

/** The offer's text and button title for what arrived, the tool it needs and the window's mode; throws for an arrival it doesn't know. */
export function offerText({ arrived, tool, mode }, words) {
  if (!Object.hasOwn(words.offers, arrived)) throw new Error(`offerText: no text for the arrival ${JSON.stringify(arrived)}`);
  const name = TOOL_NAMES[tool];
  return { text: `${words.offers[arrived]}, but ${name} is off in ${MODE_NAMES[mode]} mode.`, turnOn: `Turn On ${name}` };
}

/** The notice for what arrived needing a tool a folder's history hides, in place of an offer to turn it on. */
export function folderRefusal({ arrived, tool }, words) {
  if (!Object.hasOwn(words.offers, arrived)) throw new Error(`folderRefusal: no text for the arrival ${JSON.stringify(arrived)}`);
  return `${words.offers[arrived]}, but this folder doesn't use Git, which ${TOOL_NAMES[tool]} needs.`;
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function malformed(field, expected, value) {
  return new Error(`parseModeReply: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}
