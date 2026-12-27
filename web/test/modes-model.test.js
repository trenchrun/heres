import { test } from 'node:test';
import assert from 'node:assert/strict';
import { QUESTION, modeRows, modeWords, parseModesReply, resetButton } from '../js/modes-model.js';
import { loadFixtures, recorded } from './helpers.js';

const fixture = recorded(loadFixtures('modes'), 'modes');

function reply() {
  return structuredClone(fixture);
}

function summary(rows) {
  return rows.map((row) => [row.region.id, row.kind, row.id, row.value]);
}

function withTool(data, modeId, toolId, change) {
  const mode = data.modes.find((candidate) => candidate.id === modeId);
  for (const region of mode.regions) {
    if (region.id === toolId) Object.assign(region, change);
    for (const tool of region.tools ?? []) if (tool.id === toolId) Object.assign(tool, change);
  }
  return data;
}

test('parseModesReply accepts the recorded reply', () => {
  assert.deepEqual(parseModesReply(reply()), fixture);
});

test('parseModesReply accepts a chosen default mode', () => {
  assert.equal(parseModesReply({ ...reply(), defaultMode: 'product' }).defaultMode, 'product');
});

const malformed = [
  [
    'a reply that isn\'t an object',
    () => [],
    /expected the reply to be an object/,
  ],
  [
    'a reply without costs',
    (data) => (delete data.costs, data),
    /expected costs to be an object/,
  ],
  [
    'a review sentence cost of 0',
    (data) => (data.costs.reviewSentence = 0, data),
    /expected costs\.reviewSentence to be a positive whole number, got 0/,
  ],
  [
    'a reply without a screenshot cost',
    (data) => (delete data.costs.screenshotTokens, data),
    /expected costs\.screenshotTokens to be a positive whole number, got undefined/,
  ],
  [
    'a reply without a version notes instruction cost',
    (data) => (delete data.costs.versionNotesInstruction, data),
    /expected costs\.versionNotesInstruction to be a positive whole number, got undefined/,
  ],
  [
    'a reply without a keep_notes tool cost',
    (data) => (delete data.costs.keepNotesTool, data),
    /expected costs\.keepNotesTool to be a positive whole number, got undefined/,
  ],
  [
    'an unknown default mode',
    (data) => ({ ...data, defaultMode: 'design' }),
    /expected defaultMode to be engineering, product or null, got "design"/,
  ],
  [
    'modes that aren\'t an array',
    (data) => ({ ...data, modes: {} }),
    /expected modes to be an array/,
  ],
  [
    'an unknown mode',
    (data) => (data.modes[1].id = 'design', data),
    /expected modes\[1\]\.id to be engineering or product, got "design"/,
  ],
  [
    'a mode without customized',
    (data) => (delete data.modes[0].customized, data),
    /expected modes\[0\]\.customized to be true or false/,
  ],
  [
    'a mode without regions',
    (data) => (delete data.modes[0].regions, data),
    /expected modes\[0\]\.regions to be an array/,
  ],
  [
    'a region id without a name',
    (data) => (data.modes[0].regions[1].id = 'filmstrip', data),
    /expected modes\[0\]\.regions\[1\]\.id to be a region Heres names, got "filmstrip"/,
  ],
  [
    'an unknown region kind',
    (data) => (data.modes[0].regions[0].kind = 'tabs', data),
    /expected modes\[0\]\.regions\[0\]\.kind to be choice or switches, got "tabs"/,
  ],
  [
    'an option without a name',
    (data) => (data.modes[0].regions[1].options.push('filmstrip'), data),
    /expected modes\[0\]\.regions\[1\]\.options\[2\] to be a tool Heres names, got "filmstrip"/,
  ],
  [
    'a choice outside its options',
    (data) => (data.modes[0].regions[1].value = 'lineDiff', data),
    /expected modes\[0\]\.regions\[1\]\.value to be one of its options, got "lineDiff"/,
  ],
  [
    'a choice without customized',
    (data) => (delete data.modes[0].regions[1].customized, data),
    /expected modes\[0\]\.regions\[1\]\.customized to be true or false/,
  ],
  [
    'switches without tools',
    (data) => (delete data.modes[0].regions[4].tools, data),
    /expected modes\[0\]\.regions\[4\]\.tools to be an array/,
  ],
  [
    'a switch id without a name',
    (data) => (data.modes[0].regions[4].tools[2].id = 'filmstrip', data),
    /expected modes\[0\]\.regions\[4\]\.tools\[2\]\.id to be a tool Heres names, got "filmstrip"/,
  ],
  [
    'a switch without on',
    (data) => (delete data.modes[1].regions[5].tools[0].on, data),
    /expected modes\[1\]\.regions\[5\]\.tools\[0\]\.on to be true or false/,
  ],
  [
    'a switch without customized',
    (data) => (data.modes[1].regions[6].tools[0].customized = 'no', data),
    /expected modes\[1\]\.regions\[6\]\.tools\[0\]\.customized to be true or false/,
  ],
];

for (const [name, change, message] of malformed) {
  test(`parseModesReply rejects ${name}, naming the field`, () => {
    assert.throws(() => parseModesReply(change(reply())), (error) => error.message.startsWith('parseModesReply: ') && message.test(error.message));
  });
}

test('modeRows gives Engineering a heading per region, a choice row per choice region and a switch row per tool, the new switches off', () => {
  assert.deepEqual(summary(modeRows(parseModesReply(reply()), 'engineering')), [
    ['words', 'choice', 'words', 'gitTerms'],
    ['history', 'choice', 'history', 'laneGraph'],
    ['details', 'choice', 'details', 'commitPane'],
    ['changes', 'choice', 'changes', 'lineDiff'],
    ['fileViews', 'switch', 'renderedMarkdown', false],
    ['fileViews', 'switch', 'readingView', false],
    ['fileViews', 'switch', 'imageCompare', false],
    ['fileViews', 'switch', 'svgCompare', false],
    ['fileViews', 'switch', 'tableView', false],
    ['fileViews', 'switch', 'spreadsheetView', false],
    ['fileViews', 'switch', 'settingsView', false],
    ['fileViews', 'switch', 'notebookView', false],
    ['fileViews', 'switch', 'wordView', false],
    ['fileViews', 'switch', 'pdfView', false],
    ['fileViews', 'switch', 'slidesView', false],
    ['fileViews', 'switch', 'shownText', false],
    ['fileViews', 'switch', 'translationsView', false],
    ['fileViews', 'switch', 'quickLook', false],
    ['fileViews', 'switch', 'sitePreview', false],
    ['fileViews', 'switch', 'sitePictures', false],
    ['workingState', 'switch', 'uncommitted', true],
    ['workingState', 'switch', 'unsaved', false],
    ['workingState', 'switch', 'keptVersions', false],
    ['workingState', 'switch', 'worktrees', true],
    ['workingState', 'switch', 'drafts', false],
    ['workingState', 'switch', 'onlineDrafts', false],
    ['workingState', 'switch', 'draftStatus', false],
    ['workingState', 'switch', 'ranges', true],
    ['agent', 'switch', 'status', true],
    ['agent', 'switch', 'plainStatus', false],
    ['agent', 'switch', 'notes', true],
    ['agent', 'switch', 'selection', true],
    ['agent', 'switch', 'reviews', true],
    ['agent', 'switch', 'cloudSend', true],
    ['agent', 'switch', 'screenshots', false],
    ['agent', 'switch', 'taskCommits', false],
    ['agent', 'switch', 'plainReplies', false],
    ['agent', 'switch', 'versionNotes', false],
    ['actions', 'switch', 'fetch', true],
    ['actions', 'switch', 'pull', true],
    ['actions', 'switch', 'getLatest', false],
    ['actions', 'switch', 'switch', true],
    ['actions', 'switch', 'newBranch', true],
    ['actions', 'switch', 'cleanUp', true],
    ['actions', 'switch', 'getBack', false],
    ['actions', 'switch', 'saveCopy', false],
    ['actions', 'switch', 'startPreview', false],
  ]);
});

test('modeRows gives Product its switches, with the tools Engineering needs off', () => {
  const off = modeRows(parseModesReply(reply()), 'product').filter((row) => row.kind === 'switch' && !row.value);

  assert.deepEqual(off.map((row) => row.label), [
    'Quick Look',
    'Uncommitted',
    'Worktrees',
    'Ranges',
    'Status',
    'Send Selection',
    'Fetch',
    'Pull',
    'Switch',
    'New Branch',
    'Remove and Clean Up',
  ]);
});

test('modeRows names a choice row\'s region and options', () => {
  const [words] = modeRows(parseModesReply(reply()), 'engineering');

  assert.deepEqual(
    { region: words.region.label, label: words.label, options: words.options.map(({ value, label }) => ({ value, label })) },
    { region: 'Words', label: 'Tool', options: [{ value: 'gitTerms', label: 'Git terms' }, { value: 'plainWords', label: 'Plain words' }] },
  );
});

test('modeRows gives each choice region with two tools its second option, described', () => {
  const rows = modeRows(parseModesReply(reply()), 'product').filter((row) => row.kind === 'choice');

  assert.deepEqual(rows.map((row) => row.options.slice(1).map(({ value, label, description }) => [value, label, description])), [
    [['plainWords', 'Plain words', 'Plain words: version, draft, combined, what changed, folder, and changes not saved as a version yet.']],
    [['timeline', 'Timeline', 'One card per version, with who made it, when and its summary, and drafts not yet combined as side tracks.']],
    [['timelineCard', 'Timeline card', "The selected version's details in its timeline card. With the lane graph, the commit pane shows."]],
    [['whatChanged', 'What changed', 'One scroll of every changed file, each shown by its file view, under a summary of what changed.']],
  ]);
});

test('modeRows heads File views after Changes and describes its switches', () => {
  const rows = modeRows(parseModesReply(reply()), 'engineering').filter((row) => row.region.id === 'fileViews');

  assert.deepEqual([rows[0].region, ...rows.map((row) => [row.label, row.description])], [
    {
      id: 'fileViews',
      label: 'File views',
      description: "How each kind of file shows its changes, in the line diff's place and in What changed.",
    },
    ['Rendered Markdown', 'Markdown files as formatted documents, with their changes marked inline.'],
    ['Reading view', 'Text files as documents to read, with their changes marked inline.'],
    ['Image compare', 'Images side by side, or blended with a slider.'],
    ['SVG compare', 'SVG files drawn side by side, or blended with a slider.'],
    ['Table view', 'CSV and TSV files as a grid, with changed cells highlighted and rows and columns added and removed.'],
    ['Spreadsheet view', 'Excel workbooks as grids, sheet by sheet, with changed cells highlighted.'],
    ['Settings view', 'JSON and YAML files as a list of the settings that changed, with colors as swatches.'],
    ['Notebook view', 'Jupyter notebooks as their cells and outputs, charts included, with changes marked.'],
    ['Word view', 'Word documents as formatted documents, with their changes marked inline and their pictures shown.'],
    ['PDF view', 'PDFs as their pages, with unchanged pages folded and changed ones side by side or blended.'],
    ['Slides view', "PowerPoint decks as each slide's text, tables and pictures, with changes marked."],
    ['Shown text', 'Code files as the text people see in them, such as messages, labels and buttons, with changes marked.'],
    ['Translations view', 'Translation files as their texts beside their keys, with changes marked.'],
    [
      'Quick Look',
      'Documents, artwork, video and other files Heres has no view for, as the pictures macOS draws of them, side by side or blended.',
    ],
    ['Website preview', "A site's pages before and after what's selected, or live from its server while it runs, in place of the changes."],
    [
      'Version pictures',
      'Pictures of up to 10 pages of a site that needs a server, taken from it after each version, so earlier versions show too. '
        + 'Works with Website preview on.',
    ],
  ]);
});

test('modeRows describes the new switches', () => {
  const rows = modeRows(parseModesReply(reply()), 'engineering');
  const described = ['unsaved', 'drafts', 'onlineDrafts', 'draftStatus', 'plainStatus', 'getLatest', 'taskCommits', 'plainReplies']
    .map((id) => rows.find((row) => row.id === id))
    .map((row) => [row.label, row.description]);

  assert.deepEqual(described, [
    [
      'Unsaved changes',
      "The changes not saved as a version yet, as the first card of each folder's track in the timeline. With the lane graph, use Uncommitted.",
    ],
    ['Drafts', "The drafts switcher in the toolbar, for the folder and each draft's folder, where agents work."],
    [
      'Online drafts',
      "Drafts and new versions in the online copy, such as those of Claude's cloud sessions, on the timeline after a fetch. "
        + 'The 12 with the newest versions show.',
    ],
    ['Draft status', "On a version's card, whether it's only in a draft, not online yet, or part of your site."],
    ['Plain status', 'Your agent\'s status as a sentence in the toolbar, such as “Claude is working on Website”.'],
    ['Get latest', 'The Get latest button and Repository ▸ Get Latest: Fetch, then Pull.'],
    [
      'Task commits',
      "Asks agents to commit after each task, with a summary in plain words of what changed for your project's users, to push only when you ask, "
        + 'and to name new branches and worktrees plainly.',
    ],
    ['Plain replies', 'Asks agents to reply to review comments in plain words, without code, file names or git terms.'],
  ]);
});

test('modeRows names and describes Cloud sessions, on in both modes without a cost line', () => {
  const rows = ['engineering', 'product'].map((mode) => modeRows(parseModesReply(reply()), mode).find((row) => row.id === 'cloudSend'));

  assert.deepEqual(rows.map(({ label, value, cost }) => [label, value, cost]), [['Cloud sessions', true, null], ['Cloud sessions', true, null]]);
  assert.equal(
    rows[0].description,
    'Send Review gives comments on a version that a Claude cloud session made to that session, through your claude command. '
      + 'It uses your Claude plan, as a message you type there does.',
  );
});

test('modeRows names and describes Heres\' versions after Unsaved changes, on in Product and off in Engineering', () => {
  const row = (mode) => {
    const rows = modeRows(parseModesReply(reply()), mode).filter((candidate) => candidate.region.id === 'workingState');
    return rows[rows.findIndex((candidate) => candidate.id === 'unsaved') + 1];
  };

  assert.deepEqual(['engineering', 'product'].map((mode) => [row(mode).id, row(mode).label, row(mode).value, row(mode).cost]), [
    ['keptVersions', 'Heres\' versions', false, null],
    ['keptVersions', 'Heres\' versions', true, null],
  ]);
  assert.equal(
    row('product').description,
    'Shows the versions Heres keeps of a folder in the timeline, and offers to keep them. Versions are kept per folder, in its .git or, '
      + 'for a folder without git, in Heres\' own folder. Takes effect with the timeline.',
  );
});

test('modeRows gives Task commits and Plain replies their cost lines from the reply\'s costs', () => {
  const rows = modeRows(parseModesReply(reply()), 'product');

  assert.deepEqual(['taskCommits', 'plainReplies'].map((id) => rows.find((row) => row.id === id).cost), [
    'Costs up to about 150 tokens at the start of each agent session in a repository in this mode, and 25 with each review. Applies to new sessions.',
    'Costs up to about 25 tokens with each review an agent reads.',
  ]);
});

test('modeRows names and describes Version notes after Plain replies, on in Product and off in Engineering, with its cost line', () => {
  const row = (mode) => {
    const rows = modeRows(parseModesReply(reply()), mode);
    return rows[rows.findIndex((candidate) => candidate.id === 'plainReplies') + 1];
  };

  assert.deepEqual(['engineering', 'product'].map((mode) => [row(mode).id, row(mode).label, row(mode).value]), [
    ['versionNotes', 'Version notes', false],
    ['versionNotes', 'Version notes', true],
  ]);
  assert.deepEqual([row('product').description, row('product').cost], [
    'Asks agents to keep screenshots, examples and check results with each version, when a task changes what software shows or does '
      + 'beyond what Heres shows itself.',
    'Costs up to about 175 tokens at the start of each agent session in a repository in this mode, and up to about 500 for the keep_notes '
      + 'tool in MCP clients. Applies to new sessions.',
  ]);
});

test('Version notes\' cost line computes both counts from the reply\'s costs, rounded up', () => {
  const data = reply();
  data.costs.versionNotesInstruction = 702;
  data.costs.keepNotesTool = 1_000;

  const row = modeRows(parseModesReply(data), 'product').find((candidate) => candidate.id === 'versionNotes');

  assert.match(row.cost, /^Costs up to about 176 tokens at the start .* and up to about 250 for the keep_notes tool/);
});

test('modeRows describes Screenshots, with its cost line in tokens rounded to the nearest hundred', () => {
  const row = modeRows(parseModesReply(reply()), 'product').find((candidate) => candidate.id === 'screenshots');

  assert.deepEqual([row.label, row.description, row.cost], [
    'Screenshots',
    'A picture of what you saw with each comment on rendered text, a page or a file view, which the agent reads.',
    'Costs up to about 1,400 tokens for each screenshot an agent reads.',
  ]);
});

test('a cost line rounds its tokens up', () => {
  const data = reply();
  data.costs.sessionInstruction = 602;

  const row = modeRows(parseModesReply(data), 'engineering').find((candidate) => candidate.id === 'taskCommits');

  assert.match(row.cost, /^Costs up to about 151 tokens at the start/);
});

test('modeRows gives no other row a cost line', () => {
  const rows = ['engineering', 'product'].flatMap((modeId) => modeRows(parseModesReply(reply()), modeId));

  assert.deepEqual(
    rows.filter((row) => row.cost !== null).map((row) => row.id),
    ['screenshots', 'taskCommits', 'plainReplies', 'versionNotes', 'screenshots', 'taskCommits', 'plainReplies', 'versionNotes'],
  );
});

test('modeRows marks only the customized rows of the mode asked for', () => {
  const data = withTool(withTool(reply(), 'product', 'notes', { on: false, customized: true }), 'engineering', 'history', { customized: true });

  const customized = (modeId) => modeRows(parseModesReply(data), modeId).filter((row) => row.customized).map((row) => [row.id, row.value]);

  assert.deepEqual({ engineering: customized('engineering'), product: customized('product') }, {
    engineering: [['history', 'laneGraph']],
    product: [['notes', false]],
  });
});

test('modeRows throws for a mode the reply doesn\'t hold', () => {
  assert.throws(() => modeRows(parseModesReply(reply()), 'design'), /modeRows: no mode "design" in the reply/);
});

test('every region, tool and option in the reply has a name and a description', () => {
  const rows = ['engineering', 'product'].flatMap((modeId) => modeRows(parseModesReply(reply()), modeId));
  const options = (row) => (row.options ?? []).flatMap((option) => [option.label, option.description]);
  const texts = rows.flatMap((row) => [row.region.label, row.region.description, row.label, row.description, ...options(row)]);

  assert.deepEqual(texts.filter((text) => typeof text !== 'string' || text.length === 0), []);
});

test('a switch row\'s description is its own, and a choice row\'s is its chosen tool\'s', () => {
  const rows = modeRows(parseModesReply(reply()), 'engineering');
  const history = rows.find((row) => row.id === 'history');
  const descriptions = new Set(rows.map((row) => row.description));

  assert.deepEqual([history.description === history.options[0].description, descriptions.size], [true, rows.length]);
});

test('resetButton names the mode and is enabled only while the mode is customized', () => {
  const data = reply();
  data.modes[1].customized = true;

  const parsed = parseModesReply(data);

  assert.deepEqual([resetButton(parsed, 'engineering'), resetButton(parsed, 'product')], [
    { label: 'Reset Engineering to Defaults', enabled: false },
    { label: 'Reset Product to Defaults', enabled: true },
  ]);
});

test('the question offers each mode by name, with a description', () => {
  assert.deepEqual(
    QUESTION.modes.map(({ id, label, description }) => [id, label, description.length > 0]),
    [['engineering', 'Engineering', true], ['product', 'Product', true]],
  );
});

test('modeRows names and describes Get this version back, Save a copy and Start Preview after Clean Up, on in Product', () => {
  const actions = (mode) => modeRows(parseModesReply(reply()), mode).filter((row) => row.region.id === 'actions');
  const product = actions('product');

  assert.deepEqual(product.slice(-4).map((row) => [row.label, row.value, row.description]), [
    ['Remove and Clean Up', false, 'Remove Worktree…, Repository ▸ Clean Up…, and the Clean Up… button.'],
    [
      'Get this version back',
      true,
      "Get This Version Back… on a version's card and menu, Get This File Back in a file's ⋯ menu, and Undo.",
    ],
    ['Save a copy', true, "Save a Copy… on a version's card and menu, and Save a Copy of This File… in a file's ⋯ menu."],
    [
      'Start Preview',
      true,
      'Starts the server .claude/launch.json names, after showing its command, and stops it when the window closes. Works with Website preview on.',
    ],
  ]);
});

test('modeWords gives Engineering git terms and Product plain words', () => {
  assert.deepEqual([modeWords(reply(), 'engineering'), modeWords(reply(), 'product')], ['gitTerms', 'plainWords']);
});

test('modeWords follows a customized Words choice', () => {
  assert.equal(modeWords(withTool(reply(), 'engineering', 'words', { value: 'plainWords', customized: true }), 'engineering'), 'plainWords');
});

test('modeWords throws for a mode the reply doesn\'t hold', () => {
  assert.throws(() => modeWords({ ...reply(), modes: [] }, 'product'), /modeWords: no mode "product" in the reply/);
});
