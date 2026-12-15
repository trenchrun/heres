/** The agent statuses of a repository's worktrees: the `agentStatus` reply's sessions, each worktree's most urgent one, the toolbar's status and sentences. */

import { formatDate } from './format.js';
import { folderName } from './labels.js';
import { fill } from './words.js';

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

/** How recent a folder's last change is for Plain status to say so, in ms. */
export const ACTIVITY_WINDOW = HOUR_MS;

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

/** Checks the `activity` reply's data and returns its last activity in seconds since 1970, or null; throws naming what it expected. */
export function parseActivity(data) {
  if (!isObject(data)) throw activityMalformed('the reply', 'an object', data);
  const { lastActivity } = data;
  if (lastActivity !== null && !Number.isInteger(lastActivity)) throw activityMalformed('lastActivity', 'whole seconds or null', lastActivity);
  return lastActivity;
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
export function toolbarStatus(statuses, root, nowMs, { locale, timeZone } = {}, words) {
  const needing = othersNeeding(statuses, root).map(folderName);
  const needingLine = needing.length === 0 ? [] : [`Needs you: ${needing.join(', ')}`];
  const own = statuses.get(root);
  if (own === undefined) {
    if (needing.length === 0) return HIDDEN;
    return { hidden: false, state: 'needsYou', text: fill(words.status.need, { count: needing.length }), title: needingLine.join('\n') };
  }
  const text = [STATE_TEXT[own.state], formatDuration(nowMs - own.since)];
  if (needing.length > 0) text.push(fill(words.status.othersNeed, { count: needing.length }));
  const title = [...sessionLines(own, nowMs, { locale, timeZone }), ...needingLine];
  return { hidden: false, state: own.state, text: text.join(' · '), title: title.join('\n') };
}

/** A status as a sentence, with the agent's name "Claude": working on, needs you in, is done in, or is waiting in `place`. */
export function statusSentence(state, place, words) {
  return fill(words.plainStatus[state], { place });
}

/** The toolbar's plain status for the shown folder `root`, else its change at `lastActivity` (s) within the hour: { hidden, state, text, title }. */
export function plainStatus(statuses, root, places, nowMs, words, { locale, timeZone, lastActivity = null } = {}) {
  const needing = othersNeeding(statuses, root).map((path) => statusSentence('needsYou', placeOf(path, places), words));
  const others = needing.length === 0 ? [] : [fill(words.plainStatus.othersNeed, { count: needing.length })];
  const own = statuses.get(root);
  if (own === undefined) {
    const activity = activitySentence(lastActivity, placeOf(root, places), nowMs, words);
    if (activity !== null) {
      const title = [`Last change: ${formatDate(lastActivity, nowMs, { locale, timeZone })}`, ...needing];
      return { hidden: false, state: 'activity', text: [activity, ...others].join(' · '), title: title.join('\n') };
    }
    if (needing.length === 0) return HIDDEN;
    const text = needing.length === 1 ? needing[0] : fill(words.plainStatus.need, { count: needing.length });
    return { hidden: false, state: 'needsYou', text, title: needing.join('\n') };
  }
  const text = [statusSentence(own.state, placeOf(root, places), words), ...others];
  const title = [...sessionLines(own, nowMs, { locale, timeZone }), ...needing];
  return { hidden: false, state: own.state, text: text.join(' · '), title: title.join('\n') };
}

/** Each track's sentence and state, keyed by track id: the most urgent of the folders `folders` maps to it, the first listed between equals. */
export function trackStatuses(statuses, folders, places, words) {
  const shown = new Map();
  for (const [path, status] of statuses) {
    const track = folders.get(path);
    if (track === undefined) continue;
    const top = shown.get(track);
    if (top !== undefined && STATES.indexOf(top.state) <= STATES.indexOf(status.state)) continue;
    shown.set(track, { state: status.state, text: statusSentence(status.state, placeOf(path, places), words) });
  }
  return shown;
}

/** A duration as "now" (under a minute), "<n> min", "<n> h" or "<n> d", rounded down. */
export function formatDuration(ms) {
  if (ms < MINUTE_MS) return 'now';
  if (ms < HOUR_MS) return `${Math.floor(ms / MINUTE_MS)} min`;
  if (ms < DAY_MS) return `${Math.floor(ms / HOUR_MS)} h`;
  return `${Math.floor(ms / DAY_MS)} d`;
}

// a change in the future, as from another machine's clock, counts as just now
function activitySentence(lastActivity, place, nowMs, words) {
  if (lastActivity === null) return null;
  const ago = Math.max(0, nowMs - lastActivity * 1000);
  if (ago >= ACTIVITY_WINDOW) return null;
  if (ago < MINUTE_MS) return fill(words.plainStatus.changedNow, { place });
  return fill(words.plainStatus.changed, { place, duration: formatDuration(ago) });
}

function othersNeeding(statuses, root) {
  return [...statuses].filter(([path, status]) => path !== root && status.state === 'needsYou').map(([path]) => path);
}

function sessionLines({ task, since, at, count }, nowMs, { locale, timeZone }) {
  const clock = (time) => formatDate(time / 1000, nowMs, { locale, timeZone }).replace(/^(Today|Yesterday)/, (word) => word.toLowerCase());
  return [...(task === null ? [] : [task]), `Since ${clock(since)}, last activity ${clock(at)}`, ...(count > 1 ? [`${count} sessions`] : [])];
}

function placeOf(path, places) {
  return places.get(path) ?? folderName(path);
}

function moreUrgent(session, top) {
  const rank = STATES.indexOf(session.state) - STATES.indexOf(top.state);
  return rank < 0 || (rank === 0 && session.since > top.since);
}

function isObject(value) {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

function malformed(field, expected, value) {
  return new Error(`parseAgentStatus: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}

function activityMalformed(field, expected, value) {
  return new Error(`parseActivity: expected ${field} to be ${expected}, got ${JSON.stringify(value)}`);
}
