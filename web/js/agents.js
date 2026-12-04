/** Decides which commits an AI coding agent authored or co-authored, by the built-in agents and the `heres.agent` patterns, and the texts that name them. */

/** @typedef {{ name: string, role: 'author'|'co-author', identity: string }} Agent */
/** @typedef {{ field: 'email'|'name', source: string }} AgentPattern */

// each rule's tests apply to the lowercased name and email, and to the author and co-authors unless it names a role
const BUILT_IN_AGENTS = [
  { name: 'Claude', rules: [{ email: { is: 'noreply@anthropic.com' } }] },
  { name: 'Codex', rules: [{ email: { is: 'noreply@openai.com' } }] },
  { name: 'Copilot', rules: [{ name: { is: 'copilot-swe-agent[bot]' } }, { email: { endsWith: '+copilot@users.noreply.github.com' } }] },
  { name: 'Cursor', rules: [{ name: { is: 'cursor agent' } }, { name: { is: 'cursor' }, email: { endsWith: '@cursor.com' } }] },
  { name: 'Aider', rules: [{ role: 'author', name: { endsWith: ' (aider)' } }, { role: 'co-author', name: { startsWith: 'aider (' } }] },
  { name: 'Jules', rules: [{ name: { is: 'google-labs-jules[bot]' } }, { email: { includes: 'google-labs-jules[bot]@' } }] },
  { name: 'Devin', rules: [{ name: { is: 'devin-ai-integration[bot]' } }, { email: { includes: 'devin-ai-integration[bot]@' } }] },
];
const NO_AGENTS = Object.freeze([]);
const EVERYONE = /^[* ]*$/;

/** Reads `config -z --get-all heres.agent` output into patterns, and the values ignored for matching everyone. */
export function parseAgentPatterns({ agentPatterns }) {
  if (agentPatterns !== '' && !agentPatterns.endsWith('\0')) {
    throw new Error(`parseAgentPatterns: expected values each followed by a NUL, got ${JSON.stringify(agentPatterns)}`);
  }
  const values = agentPatterns === '' ? [] : agentPatterns.slice(0, -1).split('\0');
  const patterns = [];
  const ignored = [];
  for (const value of values) {
    const source = value.trim();
    if (EVERYONE.test(source)) ignored.push(value);
    else patterns.push({ field: source.includes('@') ? 'email' : 'name', source });
  }
  return { patterns, ignored };
}

/** Returns the agents a commit's author or co-authors match, deduplicated by name. */
export function commitAgents(commit, patterns) {
  return agentsOf(commit, patterns.map(matcher));
}

/** Returns each commit's agents, in the log's order. */
export function logAgents(commits, patterns) {
  const matchers = patterns.map(matcher);
  return commits.map((commit) => agentsOf(commit, matchers));
}

/** The agent icon's tooltip: one line per agent. */
export function agentTitle(agents) {
  return agents.map(({ name, role, identity }) => `${name}, ${role}: ${identity}`).join('\n');
}

/** One agent as the details pane lists it. */
export function agentLine({ name, role, identity }) {
  return `${name} (${role}: ${identity})`;
}

/** The toolbar notice for ignored patterns, or '' for none. */
export function ignoredPatternsNotice(ignored) {
  return ignored.map((value) => `heres.agent "${value}" is ignored: it would match every name or email.`).join(' ');
}

function matcher({ field, source }) {
  const glob = source.toLowerCase().split('*').map((part) => part.replace(/[.+?^${}()|[\]\\]/g, '\\$&')).join('.*');
  return { field, regex: new RegExp(`^${glob}$`, 's') };
}

function agentsOf(commit, matchers) {
  let agents = withAgent(NO_AGENTS, { name: commit.author, email: commit.email, role: 'author' }, matchers);
  for (const { name, email } of commit.coauthors) agents = withAgent(agents, { name, email, role: 'co-author' }, matchers);
  return agents;
}

function withAgent(agents, identity, matchers) {
  const name = agentName(identity, matchers);
  if (name === null || agents.some((agent) => agent.name === name)) return agents;
  return [...agents, { name, role: identity.role, identity: identityText(identity) }];
}

function agentName(identity, matchers) {
  const fields = { name: identity.name.toLowerCase(), email: identity.email.toLowerCase() };
  const builtIn = BUILT_IN_AGENTS.find(({ rules }) => rules.some((rule) => followsRule(fields, identity.role, rule)));
  if (builtIn) return builtIn.name;
  if (!matchers.some(({ field, regex }) => regex.test(fields[field]))) return null;
  return identity.name || identity.email;
}

function followsRule(fields, role, rule) {
  return (rule.role ?? role) === role && ['name', 'email'].every((field) => !rule[field] || passes(fields[field], rule[field]));
}

function passes(value, { is, startsWith, endsWith, includes }) {
  if (is !== undefined) return value === is;
  if (startsWith !== undefined) return value.startsWith(startsWith);
  if (endsWith !== undefined) return value.endsWith(endsWith);
  return value.includes(includes);
}

function identityText({ name, email }) {
  return [name, email && `<${email}>`].filter(Boolean).join(' ');
}
