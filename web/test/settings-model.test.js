import { test } from 'node:test';
import assert from 'node:assert/strict';
import { parseSettingsReply, savingLevel, settingRows } from '../js/settings-model.js';
import { loadFixtures, recorded } from './helpers.js';

const defaults = recorded(loadFixtures('settings'), 'settings');

function withSettings(settings) {
  return { ...structuredClone(defaults), settings: { ...defaults.settings, ...settings } };
}

function savings(rows) {
  return Object.fromEntries(rows.map((row) => [row.id, row.saving?.id ?? null]));
}

test('parseSettingsReply accepts the recorded reply', () => {
  assert.deepEqual(parseSettingsReply(defaults), defaults);
});

test('parseSettingsReply accepts a skills failure message', () => {
  const data = { ...structuredClone(defaults), skillsFailure: 'Heres couldn’t write its skills.' };

  assert.equal(parseSettingsReply(data).skillsFailure, 'Heres couldn’t write its skills.');
});

test('parseSettingsReply rejects a reply without costs, naming costs', () => {
  const { costs, ...data } = structuredClone(defaults);

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected costs /);
});

test('parseSettingsReply rejects a reply without the MCP server switches, naming settings.mcpPush', () => {
  const data = structuredClone(defaults);
  for (const key of ['mcpPush', 'mcpPlaceTools', 'mcpSelectionTools', 'mcpReviewTools']) delete data.settings[key];

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected settings\.mcpPush /);
});

for (const key of ['agentStatus', 'taskDescriptions', 'dockBadge']) {
  test(`parseSettingsReply rejects a reply without ${key}, naming settings.${key}`, () => {
    const data = structuredClone(defaults);
    delete data.settings[key];

    assert.throws(() => parseSettingsReply(data), new RegExp(`parseSettingsReply: expected settings\\.${key} `));
  });
}

test('parseSettingsReply rejects a reply without the MCP server caps, naming costs.mcpInstructions', () => {
  const data = structuredClone(defaults);
  for (const key of ['mcpInstructions', 'mcpToolGroup', 'mcpNotice']) delete data.costs[key];

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected costs\.mcpInstructions /);
});

test('parseSettingsReply rejects a non-boolean links, naming settings.links', () => {
  assert.throws(() => parseSettingsReply(withSettings({ links: 'no' })), /parseSettingsReply: expected settings\.links /);
});

test('parseSettingsReply rejects a non-boolean mcpWorktreeTools, naming settings.mcpWorktreeTools', () => {
  assert.throws(() => parseSettingsReply(withSettings({ mcpWorktreeTools: 'on' })), /parseSettingsReply: expected settings\.mcpWorktreeTools /);
});

test('parseSettingsReply rejects a sizeLimit absent from sizeLimits, naming settings.sizeLimit', () => {
  assert.throws(() => parseSettingsReply(withSettings({ sizeLimit: 7000 })), /parseSettingsReply: expected settings\.sizeLimit /);
});

test('parseSettingsReply rejects size limits that are not largest first, naming costs.sizeLimits', () => {
  const data = structuredClone(defaults);
  data.costs.sizeLimits = [6000, 12000, 25000];

  assert.throws(() => parseSettingsReply(data), /parseSettingsReply: expected costs\.sizeLimits /);
});

test('parseSettingsReply rejects a skills failure that is neither a string nor null, naming skillsFailure', () => {
  assert.throws(() => parseSettingsReply({ ...structuredClone(defaults), skillsFailure: false }), /parseSettingsReply: expected skillsFailure /);
});

test('savingLevel ranks a saving by its share of the default size limit: under a fifth, two fifths and seven tenths, then above', () => {
  assert.deepEqual(
    [4999, 5000, 9999, 10000, 17499, 17500, 25000].map((characters) => savingLevel(characters, defaults.costs).id),
    ['low', 'medium', 'medium', 'high', 'high', 'xhigh', 'xhigh'],
  );
});

test('settingRows gives the four settings in order, then the MCP server rows and the Agent status rows in their sections, with their kinds and values', () => {
  const rows = settingRows(
    withSettings({ promptHook: false, sizeLimit: 12000, mcpSelectionTools: false, mcpWorktreeTools: false, agentStatus: false, dockBadge: true }),
  );
  const mcp = 'MCP server (heres mcp)';
  const agentStatus = 'Agent status (Claude Code hooks)';

  assert.deepEqual(
    rows.map(({ id, kind, value, section }) => ({ id, kind, value, section })),
    [
      { id: 'links', kind: 'toggle', value: true, section: null },
      { id: 'promptHook', kind: 'toggle', value: false, section: null },
      { id: 'sizeLimit', kind: 'choice', value: 12000, section: null },
      { id: 'quotedLines', kind: 'toggle', value: true, section: null },
      { id: 'mcpPush', kind: 'toggle', value: true, section: mcp },
      { id: 'mcpPlaceTools', kind: 'toggle', value: true, section: mcp },
      { id: 'mcpSelectionTools', kind: 'toggle', value: false, section: mcp },
      { id: 'mcpReviewTools', kind: 'toggle', value: true, section: mcp },
      { id: 'mcpWorktreeTools', kind: 'toggle', value: false, section: mcp },
      { id: 'agentStatus', kind: 'toggle', value: false, section: agentStatus },
      { id: 'taskDescriptions', kind: 'toggle', value: false, section: agentStatus },
      { id: 'dockBadge', kind: 'toggle', value: true, section: agentStatus },
    ],
  );
});

test('each row ranks the most it saves under the default settings, and the Agent status rows, which save nothing, have no saving', () => {
  assert.deepEqual(savings(settingRows(defaults)), {
    links: 'low',
    promptHook: 'medium',
    sizeLimit: 'xhigh',
    quotedLines: 'xhigh',
    mcpPush: 'medium',
    mcpPlaceTools: 'medium',
    mcpSelectionTools: 'medium',
    mcpReviewTools: 'medium',
    mcpWorktreeTools: 'medium',
    agentStatus: null,
    taskDescriptions: null,
    dockBadge: null,
  });
});

test('the MCP server rows rank their savings by the caps in the reply: a tool group, and a notice for push', () => {
  const ranked = (costs) => savings(settingRows({ ...structuredClone(defaults), costs: { ...defaults.costs, ...costs } }));
  const mcpRows = ({ mcpPush, mcpPlaceTools, mcpSelectionTools, mcpReviewTools, mcpWorktreeTools }) => ({
    mcpPush,
    mcpPlaceTools,
    mcpSelectionTools,
    mcpReviewTools,
    mcpWorktreeTools,
  });

  assert.deepEqual(mcpRows(ranked({ mcpToolGroup: 4600, mcpNotice: 400 })), {
    mcpPush: 'medium',
    mcpPlaceTools: 'low',
    mcpSelectionTools: 'low',
    mcpReviewTools: 'low',
    mcpWorktreeTools: 'low',
  });
  assert.deepEqual(mcpRows(ranked({ mcpToolGroup: 12000 })), {
    mcpPush: 'high',
    mcpPlaceTools: 'high',
    mcpSelectionTools: 'high',
    mcpReviewTools: 'high',
    mcpWorktreeTools: 'high',
  });
});

test('the worktree tools row names read_worktrees, with the tool groups’ cost and off text', () => {
  const { label, description, cost, offText } = settingRows(defaults).find((row) => row.id === 'mcpWorktreeTools');

  assert.deepEqual(
    { label, description, cost, offText },
    {
      label: 'Worktree tools',
      description: 'The read_worktrees tool.',
      cost: 'Costs their definitions in each session that loads the server, less when the client defers them.',
      offText: 'Off: not listed; agents use the heres commands. Applies to new sessions.',
    },
  );
});

test('the place tools row’s off text says plugin sessions then link only on request, and the other tool groups keep the shared text', () => {
  const offTexts = Object.fromEntries(settingRows(defaults).map((row) => [row.id, row.offText]));
  const shared = 'Off: not listed; agents use the heres commands. Applies to new sessions.';

  assert.match(offTexts.mcpPlaceTools, /^Off: not listed; agents use the heres commands, and plugin sessions link only when you ask for Heres\./);
  assert.match(offTexts.mcpPlaceTools, /Applies to new sessions\.$/);
  assert.deepEqual([offTexts.mcpSelectionTools, offTexts.mcpReviewTools, offTexts.mcpWorktreeTools], [shared, shared, shared]);
});

test('the links row’s cost names the linking skill’s description and the MCP server’s instructions line in plugin sessions', () => {
  const { cost } = settingRows(defaults).find((row) => row.id === 'links');

  assert.match(cost, /the linking skill's/);
  assert.match(cost, /a line of the MCP server's instructions in plugin sessions/);
});

test('the agent status row names the plugin’s hooks and those set up by hand as the statuses’ source', () => {
  const { description } = settingRows(defaults).find((row) => row.id === 'agentStatus');

  assert.match(description, /the Claude Code plugin's hooks, or those set up by hand from docs\/claude-code\.md/);
});

test('quoted lines save less under a lower size limit', () => {
  assert.deepEqual(
    [25000, 12000, 6000].map((sizeLimit) => savings(settingRows(withSettings({ sizeLimit }))).quotedLines),
    ['xhigh', 'high', 'medium'],
  );
});

test('the size limit offers each limit by size, the smaller ones with their savings', () => {
  const size = settingRows(defaults).find((row) => row.id === 'sizeLimit');

  assert.deepEqual(size.options, [
    { value: 25000, label: 'Largest' },
    { value: 12000, label: 'Smaller, high savings' },
    { value: 6000, label: 'Smallest, extra high savings' },
  ]);
});

test('no row shows a number', () => {
  const texts = settingRows(defaults).flatMap((row) => [
    row.label,
    row.description,
    row.cost,
    row.offText,
    ...(row.options ?? []).map((option) => option.label),
  ]);

  assert.deepEqual(
    texts.filter((text) => /\d/.test(text)),
    [],
  );
});
