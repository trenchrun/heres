import { test } from 'node:test';
import assert from 'node:assert/strict';
import { cleanOutput, failureMessage, offersServers, serverRows } from '../js/server-rows.js';
import { WORDS } from '../js/words.js';

const server = (fields = {}) => ({
  name: 'web', origin: 'http://localhost:3000', state: 'notRunning', place: null, html: null, instance: null, launch: null, run: null, ...fields,
});
const launch = { entry: 0, command: 'npm run dev', folder: '' };
const run = (phase, fields = {}) => ({ id: 'R1', phase, output: 'ready\n', reason: null, ...fields });
const failed = run('failed', { output: 'no vite\n\n', reason: 'It ended with exit code 1' });
const canStart = { canStart: true };

for (const [name, fields, options, expected] of [
  ['a failed run can start again', { launch, run: failed }, canStart, ['failed', 'start', 'no vite']],
  ['a failed run can\'t start while Start Preview is off', { launch, run: failed }, { canStart: false }, ['failed', null, 'no vite']],
  ['a failed run whose entry is gone can\'t start', { run: failed }, canStart, ['failed', null, 'no vite']],
  ['a starting run can stop', { launch, run: run('starting', { output: '' }) }, canStart, ['starting', 'stop', '']],
  ['a starting run whose entry is gone can stop', { run: run('starting') }, canStart, ['starting', 'stop', 'ready']],
  ['a running run can stop', { state: 'running', launch, run: run('running') }, canStart, ['running', 'stop', 'ready']],
  ['a running run whose entry is gone can stop', { state: 'running', run: run('running') }, { canStart: false }, ['running', 'stop', 'ready']],
  ['a server someone else started can\'t stop', { state: 'running', launch }, canStart, ['running', null, null]],
  ['a server with a command can start', { launch }, canStart, ['startable', 'start', null]],
  ['a server whose port another folder has can start', { state: 'elsewhere', place: 'shop', launch }, canStart, ['startable', 'start', null]],
  ['a server with a command is blocked while Start Preview is off', { launch }, { canStart: false }, ['blocked', null, null]],
  ['a server without a command is blocked', { state: 'otherWorktree', place: 'fix' }, canStart, ['blocked', null, null]],
]) {
  test(name, () => {
    const shown = server(fields);
    const [state, action, output] = expected;

    assert.deepEqual(serverRows([shown], options), [{ state, server: shown, action, output }]);
  });
}

test('the rows keep the servers\' order', () => {
  const servers = [server({ name: 'api', launch }), server({ state: 'running' })];

  assert.deepEqual(serverRows(servers, canStart).map((row) => row.server.name), ['api', 'web']);
});

for (const [name, output, expected] of [
  ['plain text as it is', '> dev\n\n  ready in 1 s', '> dev\n\n  ready in 1 s'],
  ['text without its colors', '\x1b[1m\x1b[38;5;196merror\x1b[0m: no \x1b[4mvite\x1b[24m', 'error: no vite'],
  ['text without cursor codes', '\x1b[2J\x1b[H\x1b[?25lready\x1b[?25h\x1b7\x1b(B', 'ready'],
  ['a link as its text', 'open \x1b]8;;http://localhost:3000\x1b\\the site\x1b]8;;\x1b\\ now', 'open the site now'],
  ['no window title', '\x1b]0;vite\x07ready', 'ready'],
  ['nothing of a code cut at the end', 'ready\x1b[38;5', 'ready'],
  ['a progress line as it ended', '10%\r50%\r100%\ndone', '100%\ndone'],
  ['a progress line still at its last step', '10%\r50%\r', '50%'],
  ['a line that Windows ended', 'one\r\ntwo\r\n', 'one\ntwo'],
  ['no blank lines at the end', '\nready\n\n \t\n\x1b[0m\n', '\nready'],
  ['nothing for blank lines alone', '\n \n', ''],
]) {
  test(`cleanOutput gives ${name}`, () => {
    assert.equal(cleanOutput(output), expected);
  });
}

const failure = { command: 'npm run dev', folder: '', reason: 'It ended with exit code 1', output: 'sh: vite: command not found' };

test('a failure\'s message has the command, the output and the reason, the same in both vocabularies', () => {
  const expected = [
    'This site\'s dev server doesn\'t start. Fix it. I ran `npm run dev`, and it printed:',
    '```\nsh: vite: command not found\n```',
    'It ended with exit code 1.',
  ].join('\n\n');

  assert.deepEqual([failureMessage(failure, WORDS.gitTerms), failureMessage(failure, WORDS.plainWords)], [expected, expected]);
});

test('a failure\'s message names the folder under the top level', () => {
  assert.match(failureMessage({ ...failure, folder: 'apps/site' }, WORDS.gitTerms), /I ran `npm run dev` in `apps\/site`, and it printed:\n/);
});

test('a failure\'s message has the output\'s last 40 lines, marked as cut only when there are more', () => {
  const lines = Array.from({ length: 41 }, (_, index) => `line ${index + 1}`);
  const printed = (output) => failureMessage({ ...failure, output: output.join('\n') }, WORDS.gitTerms).split('```')[1];

  assert.equal(printed(lines), `\n…\n${lines.slice(1).join('\n')}\n`);
  assert.equal(printed(lines.slice(1)), `\n${lines.slice(1).join('\n')}\n`);
});

test('a failure\'s message keeps backticks of the command and the output apart from its own', () => {
  const message = failureMessage({ ...failure, command: 'node \'`a`.js\'', output: 'use ```js' }, WORDS.gitTerms);

  assert.match(message, /I ran ``node '`a`\.js'``, and it printed:\n\n````\nuse ```js\n````\n/);
});

test('the message of a server that printed nothing says so', () => {
  assert.equal(
    failureMessage({ ...failure, output: '' }, WORDS.gitTerms),
    'This site\'s dev server doesn\'t start. Fix it. I ran `npm run dev`, and it printed nothing.\n\nIt ended with exit code 1.',
  );
});

test('the message of a server that never ran asks to install what its command needs, with Heres\' reason', () => {
  assert.equal(
    failureMessage({ ...failure, folder: 'web', reason: 'Heres found no program at ./dev.', output: null }, WORDS.gitTerms),
    'This site\'s dev server doesn\'t start. Install what its command needs, or fix the command in .claude/launch.json. '
      + 'I tried to run `npm run dev` in `web`, and Heres said: “Heres found no program at ./dev.”',
  );
});

const startable = serverRows([server({ launch })], canStart);
const blocked = serverRows([server()], canStart);
const started = serverRows([server(), server({ state: 'running', run: run('running') })], canStart);
const elsewhere = serverRows([server({ state: 'running', launch })], canStart);

for (const [name, rows, source, offered] of [
  ['a site from files with a server that can start', startable, 'files', false],
  ['a site from files with a server Heres runs', started, 'files', true],
  ['a site from its server, live or as pictures, with one that can start', startable, 'server', true],
  ['a site from its server with one Heres runs', started, 'server', true],
  ['a site from its server with one someone else runs', elsewhere, 'server', false],
  ['a site from its server with one that can\'t start', blocked, 'server', false],
  ['a failed run', serverRows([server({ launch, run: failed })], canStart), 'files', true],
  ['no servers', [], 'server', false],
]) {
  test(`the Server button is ${offered ? 'shown' : 'hidden'} for ${name}`, () => {
    assert.equal(offersServers(rows, { source }), offered);
  });
}
