/** Decides which drafts go to the Claude cloud session that made their version, and which to agents on this Mac. */

import { CHECK_COMMENTS } from './review-message.js';
import { drafts } from './review.js';
import { fill } from './words.js';

/** @typedef {{ session: string|null, count: number, error: string|null, screenshots: boolean, unstored: string|null }} Sent
             a destination's send: why it failed, whether it left screenshots out, and why its session couldn't be stored */

const CLOUD_AUTHOR = 'noreply@anthropic.com';
const SESSION_KEY = 'claude-session';
const SESSION_LINE = /^([\w-]+):[ \t]*https:\/\/claude\.ai\/code\/(session_[^\s?]*)(?:\?\S*)?\s*$/;
const SESSION = /^session_[A-Za-z0-9]{10,64}$/;

/** The cloud session that made a version, from `parseCommit`'s result; null for none. */
export function sessionOf({ authorEmail, message }) {
  if (authorEmail.toLowerCase() !== CLOUD_AUTHOR) return null;
  const lines = message.split('\n').map((line) => SESSION_LINE.exec(line)).filter((found) => found?.[1].toLowerCase() === SESSION_KEY);
  const session = lines.at(-1)?.[2] ?? '';
  return SESSION.test(session) ? session : null;
}

/** The versions of the drafts whose session isn't known yet, each once. */
export function versionsToRead(review, sessions) {
  const versions = draftsOf(review).map(({ commit }) => commit);
  return [...new Set(versions.filter((version) => version != null && !sessions.has(version)))];
}

/** Where the drafts go: [{ session: string|null, keys: number[] }], sessions first, null for agents on this Mac. */
export function destinations(review, { sessions, finished, refused, on }) {
  const keys = new Map();
  for (const { key, commit } of draftsOf(review)) {
    const made = on && !finished.has(commit) ? (sessions.get(commit) ?? null) : null;
    const session = refused.has(made) ? null : made;
    keys.set(session, [...(keys.get(session) ?? []), key]);
  }
  const groups = [...keys].map(([session, held]) => ({ session, keys: held }));
  return [...groups.filter(({ session }) => session !== null), ...groups.filter(({ session }) => session === null)];
}

/** The Send button's text and tooltip for the destinations. */
export function sendLabel(destinations, words) {
  const texts = words.review;
  const count = destinations.reduce((total, { keys }) => total + keys.length, 0);
  if (count === 0) return { text: 'Send Review', title: '' };
  if (destinations.length === 1) return { text: fill(destinations[0].session === null ? texts.send : texts.sendToCloud, { count }), title: '' };
  const counts = destinations.map(({ session, keys }) => fill(session === null ? texts.countToLocal : texts.countToCloud, { count: keys.length }));
  return { text: fill(texts.send, { count }), title: counts.join(', ') };
}

/** The notice after a Send Review, from each destination's `Sent`: { text, failure, action, session }, the action's session; null when nothing was sent. */
export function sendNotice(results, words) {
  if (results.length === 0) return null;
  const texts = words.review;
  const [failed, sent] = [results.filter(({ error }) => error !== null), results.filter(({ error }) => error === null)];
  const cloud = sent.filter(({ session }) => session !== null);
  const local = sent.find(({ session }) => session === null);
  if (local !== undefined && results.length === 1) {
    return { text: fill(texts.reviewSent, { sentence: CHECK_COMMENTS }), failure: false, action: 'copySentence', session: null };
  }
  const unstored = cloud.filter((result) => result.unstored !== null).map((result) => fill(texts.cloudNotStored, { error: result.unstored }));
  const failures = failed.map(({ session, error }) => {
    if (session !== null) return fill(texts.cloudNotSent, { error });
    return fill(results.length === 1 ? texts.reviewNotSent : texts.localNotSent, { error });
  });
  const parts = [
    ...(cloud.length === 0 ? [] : [fill(texts.cloudSent, { count: cloud.reduce((total, { count }) => total + count, 0) })]),
    ...(cloud.some(({ screenshots }) => screenshots) ? [texts.screenshotsNotSent] : []),
    ...(local === undefined ? [] : [fill(texts.localSent, { count: local.count })]),
    ...unstored,
    ...failures,
  ];
  const session = cloud[0]?.session ?? null;
  const failure = failures.length > 0 || unstored.length > 0;
  return { text: [...new Set(parts)].join(' '), failure, action: session === null ? null : 'openSession', session };
}

function draftsOf(review) {
  return review === null ? [] : drafts(review);
}
