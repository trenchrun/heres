/** The Settings page's modes: checks the `modes` reply, and builds the mode question and each mode's rows. */

import { MODE_NAMES, TOOL_NAMES } from './tools.js';

const REGION_KINDS = ['choice', 'switches'];
const CHOICE_LABEL = 'Tool';
const COSTS = ['charactersPerToken', 'sessionInstruction', 'reviewSentence', 'screenshotTokens', 'versionNotesInstruction', 'keepNotesTool'];

// one line per region and tool; a switch's says what it shows
const DESCRIPTIONS = {
  words: 'The words the window uses for commits, branches and changes.',
  gitTerms: "Git's own terms: commit, branch, worktree and diff.",
  plainWords: 'Plain words: version, draft, combined, what changed, folder, and changes not saved as a version yet.',
  history: 'The list of commits and how it is drawn.',
  laneGraph: 'The commit graph with branch lanes, the branches menu, Follow HEAD, the Agents filter and search.',
  timeline: 'One card per version, with who made it, when and its summary, and drafts not yet combined as side tracks.',
  details: 'What the window shows of the selected commit.',
  commitPane: 'The message, author and committer, hash, parents and refs.',
  timelineCard: "The selected version's details in its timeline card. With the lane graph, the commit pane shows.",
  changes: "The selected commit's changed files and how their changes show.",
  lineDiff: 'The changed files, and the diff with word highlights and its side-by-side layout, with Download in a partial clone.',
  whatChanged: 'One scroll of every changed file, each shown by its file view, under a summary of what changed.',
  fileViews: "How each kind of file shows its changes, in the line diff's place and in What changed.",
  renderedMarkdown: 'Markdown files as formatted documents, with their changes marked inline.',
  readingView: 'Text files as documents to read, with their changes marked inline.',
  imageCompare: 'Images side by side, or blended with a slider.',
  svgCompare: 'SVG files drawn side by side, or blended with a slider.',
  tableView: 'CSV and TSV files as a grid, with changed cells highlighted and rows and columns added and removed.',
  spreadsheetView: 'Excel workbooks as grids, sheet by sheet, with changed cells highlighted.',
  settingsView: 'JSON and YAML files as a list of the settings that changed, with colors as swatches.',
  notebookView: 'Jupyter notebooks as their cells and outputs, charts included, with changes marked.',
  wordView: 'Word documents as formatted documents, with their changes marked inline and their pictures shown.',
  pdfView: 'PDFs as their pages, with unchanged pages folded and changed ones side by side or blended.',
  slidesView: "PowerPoint decks as each slide's text, tables and pictures, with changes marked.",
  shownText: 'Code files as the text people see in them, such as messages, labels and buttons, with changes marked.',
  translationsView: 'Translation files as their texts beside their keys, with changes marked.',
  quickLook: 'Documents, artwork, video and other files Heres has no view for, as the pictures macOS draws of them, side by side or blended.',
  sitePreview: "A site's pages before and after what's selected, or live from its server while it runs, in place of the changes.",
  sitePictures:
    'Pictures of up to 10 pages of a site that needs a server, taken from it after each version, so earlier versions show too. '
    + 'Works with Website preview on.',
  workingState: 'The work beside the commits.',
  uncommitted: 'The Uncommitted toggle and Show Uncommitted Changes, for the changes not yet committed.',
  unsaved: "The changes not saved as a version yet, as the first card of each folder's track in the timeline. With the lane graph, use Uncommitted.",
  keptVersions:
    'Shows the versions Heres keeps of a folder in the timeline, and offers to keep them. Versions are kept per folder, in its .git or, '
    + "for a folder without git, in Heres' own folder. Takes effect with the timeline.",
  worktrees: 'The worktree switcher and its popover, and Switch to Worktree.',
  drafts: "The drafts switcher in the toolbar, for the folder and each draft's folder, where agents work.",
  onlineDrafts:
    "Drafts and new versions in the online copy, such as those of Claude's cloud sessions, on the timeline after a fetch. "
    + 'The 12 with the newest versions show.',
  draftStatus: "On a version's card, whether it's only in a draft, not online yet, or part of your site.",
  ranges: "The range control and Review Work, for a branch's commits since its base.",
  agent: 'What the window shows of your agents, and what it sends them.',
  status: "Each agent's status in the toolbar and the worktree switcher.",
  plainStatus: "Your agent's status as a sentence in the toolbar, such as “Claude is working on Website”.",
  notes: "An agent's notes: the notes bar, the notes in the panes, the notes agents keep with versions, and Previous Note and Next Note.",
  selection: 'Send Selection to Agent (⌘↩), and the Send … to Agent items of the context menus.',
  reviews: 'Comments in the panes, the review bar, Add Comment, Send Review (⇧⌘↩), and Previous Comment and Next Comment.',
  cloudSend:
    'Send Review gives comments on a version that a Claude cloud session made to that session, through your claude command. '
    + 'It uses your Claude plan, as a message you type there does.',
  screenshots: 'A picture of what you saw with each comment on rendered text, a page or a file view, which the agent reads.',
  taskCommits:
    "Asks agents to commit after each task, with a summary in plain words of what changed for your project's users, to push only when you ask, "
    + 'and to name new branches and worktrees plainly.',
  plainReplies: 'Asks agents to reply to review comments in plain words, without code, file names or git terms.',
  versionNotes:
    'Asks agents to keep screenshots, examples and check results with each version, when a task changes what software shows or does '
    + 'beyond what Heres shows itself.',
  actions: "What the window does with git and your site's server.",
  fetch: 'The Fetch button and Repository ▸ Fetch, and the fetch when a window opens.',
  pull: 'The Pull button and Repository ▸ Pull, and Switch and Pull.',
  getLatest: 'The Get latest button and Repository ▸ Get Latest: Fetch, then Pull.',
  switch: 'Switching in the branch popover, Repository ▸ Switch Branch…, and the Switch to and Check Out items.',
  newBranch: 'New Branch from Here…, Repository ▸ New Branch…, and New Branch in the branch popover.',
  cleanUp: 'Remove Worktree…, Repository ▸ Clean Up…, and the Clean Up… button.',
  getBack: "Get This Version Back… on a version's card and menu, Get This File Back in a file's ⋯ menu, and Undo.",
  saveCopy: "Save a Copy… on a version's card and menu, and Save a Copy of This File… in a file's ⋯ menu.",
  startPreview:
    'Starts the server .claude/launch.json names, after showing its command, and stops it when the window closes. '
    + 'Works with Website preview on.',
};

/** The mode question's heading, one choice per mode with its description, and the footer. */
export const QUESTION = {
  heading: 'How will you use Heres?',
  modes: [
    {
      id: 'engineering',
      label: MODE_NAMES.engineering,
      description:
        "For software engineers: the commit graph with branch lanes, each commit's changed files and their line diffs, and actions on branches and worktrees.",
    },
    {
      id: 'product',
      label: MODE_NAMES.product,
      description: 'For anyone who lets an AI agent work on their files: what changed in each version, in plain words, and comments that reach the agent.',
    },
  ],
  footer: "Each repository can use the other mode from View ▸ Mode, and Settings changes the default and each mode's tools.",
};

/** Checks the `modes` reply; throws naming the first field that isn't as expected. */
export function parseModesReply(data) {
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { defaultMode, modes, costs } = data;
  if (defaultMode !== null && !Object.hasOwn(MODE_NAMES, defaultMode)) throw malformed('defaultMode', oneOf([...Object.keys(MODE_NAMES), 'null']), defaultMode);
  if (!Array.isArray(modes)) throw malformed('modes', 'an array', modes);
  modes.forEach((mode, index) => checkMode(mode, `modes[${index}]`));
  if (!isObject(costs)) throw malformed('costs', 'an object', costs);
  for (const key of COSTS) {
    if (!Number.isInteger(costs[key]) || costs[key] <= 0) throw malformed(`costs.${key}`, 'a positive whole number', costs[key]);
  }
  return data;
}

/** A mode's rows: a heading per region, then a choice row or a switch row per tool, each with its name, description and cost line or null. */
export function modeRows(reply, modeId) {
  const mode = reply.modes.find((candidate) => candidate.id === modeId);
  if (mode === undefined) throw new Error(`modeRows: no mode ${JSON.stringify(modeId)} in the reply`);
  return mode.regions.flatMap((region) => {
    const heading = { id: region.id, ...named(region.id) };
    if (region.kind === 'choice') {
      const options = region.options.map((id) => ({ value: id, ...named(id) }));
      const chosen = options.find((option) => option.value === region.value);
      const { value, customized } = region;
      const { description } = chosen;
      return [{ id: region.id, region: heading, kind: 'choice', label: CHOICE_LABEL, description, cost: null, value, options, customized }];
    }
    return region.tools.map(({ id, on, customized }) => ({
      id,
      region: heading,
      kind: 'switch',
      ...named(id),
      cost: costLine(id, reply.costs),
      value: on,
      options: null,
      customized,
    }));
  });
}

/** A mode's Words tool, `gitTerms` or `plainWords`: the value of its `words` region. */
export function modeWords(reply, modeId) {
  const mode = reply.modes.find((candidate) => candidate.id === modeId);
  if (mode === undefined) throw new Error(`modeWords: no mode ${JSON.stringify(modeId)} in the reply`);
  const words = mode.regions.find((region) => region.id === 'words');
  if (words === undefined) throw new Error(`modeWords: no words region in mode ${JSON.stringify(modeId)}`);
  return words.value;
}

/** The mode's Reset to Defaults button: its title, enabled while the mode is customized. */
export function resetButton(reply, modeId) {
  const mode = reply.modes.find((candidate) => candidate.id === modeId);
  return { label: `Reset ${MODE_NAMES[modeId]} to Defaults`, enabled: mode?.customized === true };
}

function checkMode(mode, field) {
  if (!isObject(mode)) throw malformed(field, 'an object', mode);
  if (!Object.hasOwn(MODE_NAMES, mode.id)) throw malformed(`${field}.id`, oneOf(Object.keys(MODE_NAMES)), mode.id);
  if (typeof mode.customized !== 'boolean') throw malformed(`${field}.customized`, 'true or false', mode.customized);
  if (!Array.isArray(mode.regions)) throw malformed(`${field}.regions`, 'an array', mode.regions);
  mode.regions.forEach((region, index) => checkRegion(region, `${field}.regions[${index}]`));
}

function checkRegion(region, field) {
  if (!isObject(region)) throw malformed(field, 'an object', region);
  if (!isNamed(region.id)) throw malformed(`${field}.id`, 'a region Heres names', region.id);
  if (!REGION_KINDS.includes(region.kind)) throw malformed(`${field}.kind`, 'choice or switches', region.kind);
  if (region.kind === 'choice') {
    if (!Array.isArray(region.options)) throw malformed(`${field}.options`, 'an array', region.options);
    region.options.forEach((id, index) => {
      if (!isNamed(id)) throw malformed(`${field}.options[${index}]`, 'a tool Heres names', id);
    });
    if (!region.options.includes(region.value)) throw malformed(`${field}.value`, 'one of its options', region.value);
    if (typeof region.customized !== 'boolean') throw malformed(`${field}.customized`, 'true or false', region.customized);
    return;
  }
  if (!Array.isArray(region.tools)) throw malformed(`${field}.tools`, 'an array', region.tools);
  region.tools.forEach((tool, index) => {
    const at = `${field}.tools[${index}]`;
    if (!isObject(tool)) throw malformed(at, 'an object', tool);
    if (!isNamed(tool.id)) throw malformed(`${at}.id`, 'a tool Heres names', tool.id);
    if (typeof tool.on !== 'boolean') throw malformed(`${at}.on`, 'true or false', tool.on);
    if (typeof tool.customized !== 'boolean') throw malformed(`${at}.customized`, 'true or false', tool.customized);
  });
}

function costLine(id, costs) {
  const tokens = (characters) => Math.ceil(characters / costs.charactersPerToken);
  if (id === 'taskCommits') {
    return `Costs up to about ${tokens(costs.sessionInstruction)} tokens at the start of each agent session in a repository in this mode, `
      + `and ${tokens(costs.reviewSentence)} with each review. Applies to new sessions.`;
  }
  if (id === 'versionNotes') {
    return `Costs up to about ${tokens(costs.versionNotesInstruction)} tokens at the start of each agent session in a repository in this mode, `
      + `and up to about ${tokens(costs.keepNotesTool)} for the keep_notes tool in MCP clients. Applies to new sessions.`;
  }
  if (id === 'plainReplies') return `Costs up to about ${tokens(costs.reviewSentence)} tokens with each review an agent reads.`;
  if (id === 'screenshots') {
    const hundreds = Math.round(costs.screenshotTokens / 100) * 100;
    return `Costs up to about ${hundreds.toLocaleString('en-US')} tokens for each screenshot an agent reads.`;
  }
  return null;
}

function named(id) {
  return { label: TOOL_NAMES[id], description: DESCRIPTIONS[id] };
}

function isNamed(id) {
  return typeof id === 'string' && Object.hasOwn(TOOL_NAMES, id) && Object.hasOwn(DESCRIPTIONS, id);
}

function oneOf(values) {
  return `${values.slice(0, -1).join(', ')} or ${values.at(-1)}`;
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function malformed(field, expected, value) {
  return new Error(`parseModesReply: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}
