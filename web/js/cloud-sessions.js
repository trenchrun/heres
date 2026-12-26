/** Decides which drafts go to the Claude cloud session that made their version, and which to agents on this Mac. */

import { drafts } from './review.js';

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

function draftsOf(review) {
  return review === null ? [] : drafts(review);
}
