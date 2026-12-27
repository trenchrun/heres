/** Decisions for the site servers the user starts and stops: each one's row, its output as text, and the message about one that failed. */

import { fenced } from './review-message.js';
import { serverKey } from './site-source.js';
import { fill } from './words.js';

/** @typedef {import('./site-source.js').Server} Server */
/** @typedef {'failed'|'starting'|'running'|'startable'|'blocked'} RowState */
/** @typedef {{ state: RowState, server: Server, action: 'start'|'stop'|null, output: string|null }} Row   output: null without a run */
/** @typedef {{ action: 'start'|'stop', code: string, message: string }} Refusal   why the app didn't start or stop a row's server */

const MESSAGE_LINES = 40;
// the refused starts whose cause is in the project or on the Mac
const FIXABLE = new Set(['portTaken', 'programMissing', 'startFailed']);
// how much of an output's start finds where an earlier one was cut
const START_LENGTH = 64;
// links, titles and other strings up to their end, then CSI codes, then the short ones; the output can end inside any of them
const TERMINAL_CODES = /\x1b[\]PX^_][^\x07\x1b\n]*(?:\x07|\x1b\\)?|\x1b\[[0-?]*[ -/]*[@-~]?|\x1b[ -/]*[0-~]?/g;

/** The rows of a lookup's servers, in their order; `canStart`: whether Start Preview is on. */
export function serverRows(servers, { canStart }) {
  return servers.map((server) => {
    const { launch, run } = server;
    const state = rowState(server, canStart);
    const starts = (state === 'failed' || state === 'startable') && canStart && launch !== null;
    const stops = (state === 'starting' || state === 'running') && run !== null;
    return { state, server, action: starts ? 'start' : stops ? 'stop' : null, output: run === null ? null : cleanOutput(run.output) };
  });
}

function rowState({ state, launch, run }, canStart) {
  if (run?.phase === 'failed' || run?.phase === 'starting') return run.phase;
  if (state === 'running') return 'running';
  return launch !== null && canStart ? 'startable' : 'blocked';
}

/** A run's output as text: without terminal codes, each line as its last carriage return left it, and no blank lines at the end. */
export function cleanOutput(output) {
  const lines = output.replace(TERMINAL_CODES, '').split('\n').map((line) => line.split('\r').findLast((part) => part !== '') ?? '');
  return lines.slice(0, lines.findLastIndex((line) => line.trim() !== '') + 1).join('\n');
}

/** The message that asks the agent to fix a server that failed; `output` is its row's, null for one that never ran. */
export function failureMessage({ command, folder, reason, output }, words) {
  const { site } = words;
  const ran = folder === '' ? inlineCode(command) : fill(site.commandInFolder, { command: inlineCode(command), folder: inlineCode(folder) });
  if (output === null) return fill(site.serverNeverRan, { command: ran, reason });
  const ended = `${reason}.`;
  if (output === '') return [fill(site.serverPrintedNothing, { command: ran }), ended].join('\n\n');
  const lines = output.split('\n');
  const kept = lines.length > MESSAGE_LINES ? ['…', ...lines.slice(-MESSAGE_LINES)] : lines;
  return [fill(site.serverPrinted, { command: ran }), fenced(kept, '').join('\n'), ended].join('\n\n');
}

/** Whether the view's bar shows the Server button; `source` is `siteSource`'s. */
export function offersServers(rows, { source }) {
  return rows.some(({ state, server }) => server.run !== null || (source !== 'files' && state === 'startable'));
}

/** What a server's row is known by while its state changes: its entry, its run, or its name or port. */
export function rowKey(server) {
  if (server.launch !== null) return `entry:${server.launch.entry}`;
  return server.run === null ? serverKey(server) : `run:${server.run.id}`;
}

/** Whether the view without a server offers the sentence for the agent: no row can start, starts or failed. */
export function asksAgent(rows) {
  return !rows.some(({ state }) => state === 'startable' || state === 'starting' || state === 'failed');
}

/** The message for the agent about a row's refused start, else its failed run; null when neither is for it to fix, or without the command. */
export function agentMessage({ state, server: { launch, run }, output }, refusal, words) {
  if (launch === null) return null;
  const { command, folder } = launch;
  if (refusal !== null) return FIXABLE.has(refusal.code) ? failureMessage({ command, folder, reason: refusal.message, output: null }, words) : null;
  return state === 'failed' ? failureMessage({ command, folder, reason: run.reason, output }, words) : null;
}

/** The refusals, by row key, whose row still offers what was refused. */
export function currentRefusals(refusals, rows) {
  const actions = new Map(rows.map((row) => [rowKey(row.server), row.action]));
  return new Map([...refusals].filter(([key, { action }]) => actions.get(key) === action));
}

/** The edit that turns an output shown into the next one: `drop` characters off its start, then `insert` after the next `keep`. */
export function outputEdit(before, after) {
  const drop = Math.max(0, before.indexOf(after.slice(0, START_LENGTH)));
  const rest = before.slice(drop);
  let keep = 0;
  while (keep < rest.length && rest[keep] === after[keep]) keep += 1;
  return { drop, keep, insert: after.slice(keep) };
}

function inlineCode(text) {
  const longest = Math.max(0, ...(text.match(/`+/g) ?? []).map((run) => run.length));
  const mark = '`'.repeat(longest + 1);
  return `${mark}${text}${mark}`;
}
