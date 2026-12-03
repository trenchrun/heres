/** The Settings page's model: checks the `settings` reply, and builds each setting's row with a level for the most it saves of an agent's context. */

const TOGGLES = ['links', 'promptHook', 'quotedLines'];
const COUNTS = ['charactersPerToken', 'linksDescription', 'linksSkill', 'skillDescription', 'skillCore', 'hookLimit', 'maxQuotedLines'];
// each level holds savings under `tenths` of the default size limit, the largest Heres hands an agent at once
const LEVELS = [
  { id: 'low', label: 'Low', tenths: 2 },
  { id: 'medium', label: 'Medium', tenths: 4 },
  { id: 'high', label: 'High', tenths: 7 },
  { id: 'xhigh', label: 'Extra high', tenths: Infinity },
];

/** Checks the settings reply's data; throws naming the first field that isn't as expected. */
export function parseSettingsReply(data) {
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  const { settings, costs, skillsFailure } = data;
  if (!isObject(costs)) throw malformed('costs', 'an object', costs);
  for (const key of COUNTS) {
    if (!isCount(costs[key])) throw malformed(`costs.${key}`, 'a positive whole number', costs[key]);
  }
  const limits = costs.sizeLimits;
  if (!Array.isArray(limits) || limits.length === 0 || !limits.every((limit, index) => isCount(limit) && (index === 0 || limit < limits[index - 1]))) {
    throw malformed('costs.sizeLimits', 'a list of positive whole numbers, largest first', limits);
  }
  if (!isObject(settings)) throw malformed('settings', 'an object', settings);
  for (const key of TOGGLES) {
    if (typeof settings[key] !== 'boolean') throw malformed(`settings.${key}`, 'true or false', settings[key]);
  }
  if (!limits.includes(settings.sizeLimit)) throw malformed('settings.sizeLimit', `one of costs.sizeLimits (${limits.join(', ')})`, settings.sizeLimit);
  if (skillsFailure !== null && typeof skillsFailure !== 'string') throw malformed('skillsFailure', 'a message or null', skillsFailure);
  return data;
}

/** The level of a saving of up to `characters`, by its share of the default size limit: `{ id, label }`, id low, medium, high or xhigh. */
export function savingLevel(characters, costs) {
  const { id, label } = LEVELS.find((level) => characters * 10 < level.tenths * costs.sizeLimits[0]);
  return { id, label };
}

/** The page's rows for checked reply data: id, label, kind ('toggle' or 'choice'), value, options, saving, description, cost and offText. */
export function settingRows({ settings, costs }) {
  const limits = costs.sizeLimits;
  return [
    {
      id: 'links',
      label: 'Links unprompted',
      kind: 'toggle',
      value: settings.links,
      options: null,
      saving: savingLevel(costs.linksDescription + costs.linksSkill, costs),
      description: 'Agents cite commits, files and lines as links that open in Heres, without being asked.',
      cost: 'Costs a short description in every session, and the linking skill each time an agent cites history.',
      offText: 'Off: agents link only when you ask for Heres. Applies to new sessions.',
    },
    {
      id: 'promptHook',
      label: 'Prompt hook',
      kind: 'toggle',
      value: settings.promptHook,
      options: null,
      saving: savingLevel(Math.min(costs.hookLimit, settings.sizeLimit), costs),
      description: 'A selection or review you send reaches your next prompt to an agent in that repository.',
      cost: 'Costs only what you send, within the size limit.',
      offText: 'Off: Sends reach only an agent waiting for one, or heres review.',
    },
    {
      id: 'sizeLimit',
      label: 'Size limit',
      kind: 'choice',
      value: settings.sizeLimit,
      options: limits.map((limit, index) => ({ value: limit, label: sizeLabel(index, limits.length, savingLevel(limits[0] - limit, costs)) })),
      saving: savingLevel(limits[0] - limits[limits.length - 1], costs),
      description: 'The most Heres hands an agent at once: a read of the selection or reviews, or a Send in a prompt.',
      cost: 'Costs up to the chosen limit, per read or Send.',
      offText: 'Lower: the selection keeps its first lines; reviews drop quoted lines first and never drop comments.',
    },
    {
      id: 'quotedLines',
      label: 'Quoted lines in reviews',
      kind: 'toggle',
      value: settings.quotedLines,
      options: null,
      saving: savingLevel(settings.sizeLimit, costs),
      description: 'Each review comment carries the diff lines it is on, as you saw them.',
      cost: 'Costs grow with the lines quoted, within the size limit.',
      offText: 'Off: comments carry their line numbers only; agents read the files, where the lines may have moved.',
    },
  ];
}

function sizeLabel(index, count, saving) {
  if (index === 0) return 'Largest';
  return `${index === count - 1 ? 'Smallest' : 'Smaller'}, ${saving.label.toLowerCase()} savings`;
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function isCount(value) {
  return Number.isInteger(value) && value > 0;
}

function malformed(field, expected, value) {
  return new Error(`parseSettingsReply: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}
