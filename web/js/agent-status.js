/** The agent statuses of a repository's worktrees: the `agentStatus` reply's sessions, each worktree's most urgent one, and the toolbar's status. */

import { formatDate } from './format.js';
import { folderName } from './labels.js';

/** @typedef {{ worktree: string, state: 'idle'|'working'|'needsYou'|'done', since: number, at: number, task: string|null }} AgentSession */
/** @typedef {{ state: AgentSession['state'], since: number, at: number, task: string|null, count: number }} WorktreeStatus */

// most urgent first
const STATES = ['needsYou', 'working', 'done', 'idle'];
const STATE_TEXT = { needsYou: 'Needs you', working: 'Working', done: 'Done', idle: 'Idle' };
const TIME = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?Z$/;
const MINUTE_MS = 60_000;
const HOUR_MS = 60 * MINUTE_MS;
const DAY_MS = 24 * HOUR_MS;
const HIDDEN = { hidden: true, state: null, text: '', title: '' };

/** Checks the reply's data and returns its sessions, times in ms; throws naming the first field that isn't as expected. */
export function parseAgentStatus(data) {
  if (!isObject(data)) throw malformed('the reply', 'an object', data);
  if (!Array.isArray(data.sessions)) throw malformed('sessions', 'an array', data.sessions);
  return data.sessions.map((session, index) => {
    const field = `sessions[${index}]`;
    if (!isObject(session)) throw malformed(field, 'an object', session);
    const { worktree, state, task } = session;
    if (typeof worktree !== 'string' || worktree === '') throw malformed(`${field}.worktree`, 'a path', worktree);
    if (!STATES.includes(state)) throw malformed(`${field}.state`, 'idle, working, needsYou or done', state);
    const [since, at] = ['since', 'at'].map((key) => {
      const time = TIME.test(session[key]) ? Date.parse(session[key]) : NaN;
      if (Number.isNaN(time)) throw malformed(`${field}.${key}`, 'an ISO 8601 UTC time', session[key]);
      return time;
    });
    if (task !== null && typeof task !== 'string') throw malformed(`${field}.task`, 'a string or null', task);
    return { worktree, state, since, at, task };
  });
}

/** Each listed worktree's status, keyed by path: its most urgent session, with the count of its sessions. */
export function worktreeStatuses(sessions, worktrees) {
  const statuses = new Map();
  for (const { path, bare, prunable } of worktrees) {
    if (bare || prunable || statuses.has(path)) continue;
    const own = sessions.filter((session) => session.worktree === path);
    if (own.length === 0) continue;
    const { state, since, at, task } = own.reduce((top, session) => (moreUrgent(session, top) ? session : top));
    statuses.set(path, { state, since, at, task, count: own.length });
  }
  return statuses;
}

/** The toolbar's status for the shown worktree `root`: { hidden, state, text, title }. */
export function toolbarStatus(statuses, root, nowMs, { locale, timeZone } = {}) {
  const needing = [...statuses].filter(([path, status]) => path !== root && status.state === 'needsYou').map(([path]) => folderName(path));
  const needingLine = needing.length === 0 ? [] : [`Needs you: ${needing.join(', ')}`];
  const own = statuses.get(root);
  if (own === undefined) {
    if (needing.length === 0) return HIDDEN;
    return { hidden: false, state: 'needsYou', text: `${needing.length} ${worktreesNeed(needing.length)} you`, title: needingLine.join('\n') };
  }
  const clock = (time) => formatDate(time / 1000, nowMs, { locale, timeZone }).replace(/^(Today|Yesterday)/, (word) => word.toLowerCase());
  const text = [STATE_TEXT[own.state], formatDuration(nowMs - own.since)];
  if (needing.length > 0) text.push(`${needing.length} other ${worktreesNeed(needing.length)} you`);
  const title = [
    ...(own.task === null ? [] : [own.task]),
    `Since ${clock(own.since)}, last activity ${clock(own.at)}`,
    ...(own.count > 1 ? [`${own.count} sessions`] : []),
    ...needingLine,
  ];
  return { hidden: false, state: own.state, text: text.join(' · '), title: title.join('\n') };
}

/** A duration as "now" (under a minute), "<n> min", "<n> h" or "<n> d", rounded down. */
export function formatDuration(ms) {
  if (ms < MINUTE_MS) return 'now';
  if (ms < HOUR_MS) return `${Math.floor(ms / MINUTE_MS)} min`;
  if (ms < DAY_MS) return `${Math.floor(ms / HOUR_MS)} h`;
  return `${Math.floor(ms / DAY_MS)} d`;
}

function moreUrgent(session, top) {
  const rank = STATES.indexOf(session.state) - STATES.indexOf(top.state);
  return rank < 0 || (rank === 0 && session.since > top.since);
}

function worktreesNeed(count) {
  return count === 1 ? 'worktree needs' : 'worktrees need';
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function malformed(field, expected, value) {
  return new Error(`parseAgentStatus: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}
