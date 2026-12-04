import { test } from 'node:test';
import assert from 'node:assert/strict';
import { agentLine, agentTitle, commitAgents, ignoredPatternsNotice, logAgents, parseAgentPatterns } from '../js/agents.js';
import { parseLog } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const human = { name: 'Ada Lovelace', email: 'ada@example.com' };
const id = (name, email = '') => ({ name, email });

function commit(author, ...coauthors) {
  return { hash: 'a1b2c3d4', parents: [], author: author.name, email: author.email, time: 1700000000, subject: 'Subject', coauthors };
}

const names = (agents) => agents.map((agent) => agent.name);

const builtInMatches = [
  ['Claude', 'its email ignoring case', id('Claude Sonnet 5', 'NoReply@Anthropic.com')],
  ['Codex', 'its email', id('Codex', 'noreply@openai.com')],
  ['Copilot', 'its bot name', id('Copilot-SWE-Agent[bot]', 'bot@example.com')],
  ['Copilot', 'its GitHub noreply email', id('Copilot', '198982749+Copilot@users.noreply.github.com')],
  ['Cursor', 'the name Cursor Agent', id('cursor agent', 'agent@example.com')],
  ['Cursor', 'the name Cursor with a cursor.com email', id('Cursor', 'cursoragent@cursor.com')],
  ['Jules', 'its bot name', id('google-labs-jules[bot]', 'jules@example.com')],
  ['Jules', 'an email holding its bot name', id('Jules', '161369871+google-labs-jules[bot]@users.noreply.github.com')],
  ['Devin', 'its bot name', id('devin-ai-integration[bot]', 'devin@example.com')],
  ['Devin', 'an email holding its bot name', id('Devin', '158243242+devin-ai-integration[bot]@users.noreply.github.com')],
];

for (const [agent, rule, identity] of builtInMatches) {
  test(`commitAgents names ${agent} by ${rule}, as the author and as a co-author`, () => {
    assert.deepEqual([names(commitAgents(commit(identity), [])), names(commitAgents(commit(human, identity), []))], [[agent], [agent]]);
  });
}

const nearMisses = [
  ['Claude', 'an email that only starts with its own', id('Claude', 'noreply@anthropic.com.evil')],
  ['Codex', 'an email that only ends with its own', id('Codex', 'xnoreply@openai.com')],
  ['Copilot', 'a GitHub noreply email without the +', id('Copilot', 'copilot@users.noreply.github.com')],
  ['Cursor', 'the name Cursor with another email', id('Cursor', 'cursor@gmail.com')],
  ['Jules', 'a name holding its bot name', id('my google-labs-jules[bot] fan', 'fan@example.com')],
  ['Devin', 'a name holding its bot name', id('not-devin-ai-integration[bot]', 'me@example.com')],
];

for (const [agent, miss, identity] of nearMisses) {
  test(`commitAgents does not name ${agent} for ${miss}`, () => {
    assert.deepEqual([commitAgents(commit(identity), []), commitAgents(commit(human, identity), [])], [[], []]);
  });
}

test('commitAgents names Aider by an author name ending in (aider) and a co-author name starting with aider (', () => {
  const author = commit(id('Test Author (aider)', 'author@example.com'));
  const coauthor = commit(human, id('aider (gpt-5)'));

  assert.deepEqual([commitAgents(author, []), commitAgents(coauthor, [])], [
    [{ name: 'Aider', role: 'author', identity: 'Test Author (aider) <author@example.com>' }],
    [{ name: 'Aider', role: 'co-author', identity: 'aider (gpt-5)' }],
  ]);
});

test('commitAgents does not name Aider for a co-author name ending in (aider) or an author name starting with aider (', () => {
  const coauthor = commit(human, id('Someone (aider)', 'someone@example.com'));
  const author = commit(id('aider (gpt-5)', 'aider@example.com'));

  assert.deepEqual([commitAgents(coauthor, []), commitAgents(author, [])], [[], []]);
});

test('commitAgents finds no agents on a human commit with a human co-author', () => {
  assert.deepEqual(commitAgents(commit(human, id('Grace Hopper', 'grace@navy.example')), []), []);
});

const patterns = (...values) => parseAgentPatterns({ agentPatterns: values.map((value) => `${value}\0`).join('') }).patterns;
const matched = (values, ...identities) => identities.map((identity) => names(commitAgents(commit(human, identity), patterns(...values))));

test('parseAgentPatterns reads a trimmed value holding @ as an email pattern and any other as a name pattern', () => {
  assert.deepEqual(parseAgentPatterns({ agentPatterns: ' bot@corp.example \0Corp Bot*\0' }), {
    patterns: [{ field: 'email', source: 'bot@corp.example' }, { field: 'name', source: 'Corp Bot*' }],
    ignored: [],
  });
});

test('parseAgentPatterns reads empty output as no patterns', () => {
  assert.deepEqual(parseAgentPatterns({ agentPatterns: '' }), { patterns: [], ignored: [] });
});

test('parseAgentPatterns ignores, as written, the values that are empty or hold only * and spaces', () => {
  assert.deepEqual(parseAgentPatterns({ agentPatterns: '\0*\0 * * \0**\0*bot*\0' }), {
    patterns: [{ field: 'name', source: '*bot*' }],
    ignored: ['', '*', ' * * ', '**'],
  });
});

test('parseAgentPatterns rejects output that does not end in a NUL', () => {
  assert.throws(
    () => parseAgentPatterns({ agentPatterns: 'bot@corp.example\0Corp Bot' }),
    /^Error: parseAgentPatterns: expected values each followed by a NUL, got "bot@corp.example\\u0000Corp Bot"$/,
  );
});

test('commitAgents names a pattern agent after the identity an email or a name pattern matches', () => {
  const corp = patterns('bot@corp.example', 'Release Bot');
  const agents = commitAgents(commit(id('Release Bot', 'release@example.com'), id('Corp Bot', 'bot@corp.example')), corp);

  assert.deepEqual(agents, [
    { name: 'Release Bot', role: 'author', identity: 'Release Bot <release@example.com>' },
    { name: 'Corp Bot', role: 'co-author', identity: 'Corp Bot <bot@corp.example>' },
  ]);
});

test('commitAgents matches a pattern\'s * to any run of characters, empty or not, in the middle and at either end', () => {
  const values = ['*@agents.corp.example', 'Corp Bot*', 'ci-*@corp.example'];
  const identities = [id('X', 'x@agents.corp.example'), id('Corp Bot', 'cb@example.com'), id('CI', 'ci-linux@corp.example'), id('CI', 'ci-@corp.example')];

  assert.deepEqual(matched(values, ...identities), [['X'], ['Corp Bot'], ['CI'], ['CI']]);
});

test('commitAgents matches patterns ignoring case', () => {
  const identities = [id('X', 'x@AGENTS.corp.example'), id('CORP BOT', 'cb@example.com')];

  assert.deepEqual(matched(['*@Agents.Corp.Example', 'corp bot'], ...identities), [['X'], ['CORP BOT']]);
});

test('commitAgents reads every pattern character but * literally', () => {
  const identities = [id('A', '[bot].v1+(ci)@corp.example'), id('B', 'b.v11(ci)@corp.example'), id('C', '[bot]xv1+(ci)@corp.example')];

  assert.deepEqual(matched(['[bot].v1+(ci)@corp.example'], ...identities), [['A'], [], []]);
});

test('commitAgents matches a pattern against the whole email or name', () => {
  const identities = [id('Robot', 'robot@corp.example'), id('Bot', 'bot@corp.example.net'), id('Corp Bot 2', 'cb@example.com')];

  assert.deepEqual(matched(['bot@corp.example', 'Corp Bot'], ...identities), [[], [], []]);
});

const claude = id('Claude Sonnet 5', 'noreply@anthropic.com');

test('commitAgents names a built-in agent over a pattern matching the same identity', () => {
  assert.deepEqual(names(commitAgents(commit(human, claude), patterns('*@anthropic.com'))), ['Claude']);
});

test('commitAgents gives one agent for two co-authors of the same agent, with the first identity', () => {
  const agents = commitAgents(commit(human, claude, id('Claude Opus 5', 'noreply@anthropic.com')), []);

  assert.deepEqual(agents, [{ name: 'Claude', role: 'co-author', identity: 'Claude Sonnet 5 <noreply@anthropic.com>' }]);
});

test('commitAgents lists the author before the co-authors, in trailer order', () => {
  const agents = commitAgents(commit(id('Copilot', '1+Copilot@users.noreply.github.com'), id('Codex', 'noreply@openai.com'), claude), []);

  assert.deepEqual(agents, [
    { name: 'Copilot', role: 'author', identity: 'Copilot <1+Copilot@users.noreply.github.com>' },
    { name: 'Codex', role: 'co-author', identity: 'Codex <noreply@openai.com>' },
    { name: 'Claude', role: 'co-author', identity: 'Claude Sonnet 5 <noreply@anthropic.com>' },
  ]);
});

test('commitAgents names a pattern agent without a name after its email', () => {
  const agents = commitAgents(commit(human, id('', 'bot@corp.example')), patterns('*@corp.example'));

  assert.deepEqual(agents, [{ name: 'bot@corp.example', role: 'co-author', identity: '<bot@corp.example>' }]);
});

test('logAgents returns each commit\'s agents in the log\'s order', () => {
  const agents = logAgents([commit(human), commit(human, claude), commit(id('Corp Bot', 'bot@corp.example'))], patterns('*@corp.example'));

  assert.deepEqual(agents.map(names), [[], ['Claude'], ['Corp Bot']]);
});

test('logAgents gives the commits without agents one shared frozen empty array', () => {
  const agents = logAgents([commit(human), commit(human, claude), commit(human, id('Grace Hopper', 'grace@navy.example'))], []);

  assert.ok(agents[0] === agents[2] && Object.isFrozen(agents[0]) && agents[0].length === 0);
});

const agents = [
  { name: 'Claude', role: 'co-author', identity: 'Claude Sonnet 5 <noreply@anthropic.com>' },
  { name: 'Copilot', role: 'author', identity: 'Copilot <198982749+Copilot@users.noreply.github.com>' },
];

test('agentTitle names each agent, its role and identity, one per line', () => {
  assert.equal(
    agentTitle(agents),
    'Claude, co-author: Claude Sonnet 5 <noreply@anthropic.com>\nCopilot, author: Copilot <198982749+Copilot@users.noreply.github.com>',
  );
});

test('agentLine names an agent with its role and identity in parentheses', () => {
  assert.equal(agentLine(agents[0]), 'Claude (co-author: Claude Sonnet 5 <noreply@anthropic.com>)');
});

test('ignoredPatternsNotice names each ignored value in a sentence of its own', () => {
  assert.equal(
    ignoredPatternsNotice(['*', '']),
    'heres.agent "*" is ignored: it would match every name or email. heres.agent "" is ignored: it would match every name or email.',
  );
});

test('ignoredPatternsNotice is empty without ignored values', () => {
  assert.equal(ignoredPatternsNotice([]), '');
});

test('logAgents gives the scripted commits their agents, by built-in agent and by the repo\'s heres.agent pattern, and the others none', () => {
  const scripted = loadFixtures();
  const { commits } = parseLog(recorded(scripted, 'log', { scope: 'all' }));
  const agents = logAgents(commits, parseAgentPatterns(recorded(scripted, 'refs')).patterns);
  const bySubject = Object.fromEntries(commits.flatMap((commit, index) => (agents[index].length > 0 ? [[commit.subject, agents[index]]] : [])));

  assert.deepEqual(bySubject, {
    'Work on x': [{ name: 'Codex', role: 'co-author', identity: 'Codex <noreply@openai.com>' }],
    'Add d': [{ name: 'Corp Bot', role: 'co-author', identity: 'Corp Bot <bot@corp.example>' }],
    'Add c': [{ name: 'Copilot', role: 'author', identity: 'Copilot <198982749+Copilot@users.noreply.github.com>' }],
    'Add b': [{ name: 'Aider', role: 'author', identity: 'Test Author (aider) <author@example.com>' }],
    'Add feature A': [{ name: 'Claude', role: 'co-author', identity: 'Claude Sonnet 5 <noreply@anthropic.com>' }],
  });
});
