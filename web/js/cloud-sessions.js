/** Decides which drafts go to the Claude cloud session that made their version, how they get there, and which go to agents on this Mac. */

import { CHECK_COMMENTS } from './review-message.js';
import { drafts } from './review.js';
import { fill } from './words.js';

/** @typedef {{ session: string|null, keys: number[], by?: 'send'|'copy' }} Destination */
/** @typedef {{ session: string|null, by?: 'send'|'copy', count: number, error: string|null, then?: 'refuse'|'check'|'copy'|null, screenshots: boolean,
               unstored: string|null, noun?: 'screenshots'|'pictures'|'images'|null, unopened?: string|null }} Sent
             a destination's delivery: why it failed and what that leads to, whether it left screenshots out, why its session couldn't be stored,
             and for a copied message, what its attachments are and why its session didn't open */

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

/** How a session's comments go: 'copy' without a claude command or with a picture the user added, else 'send'. */
export function delivery(comments, { found }) {
  return !found || comments.some(({ picture }) => picture != null) ? 'copy' : 'send';
}

/** What a failed send leads to: 'refuse' the session, 'check' it, or 'copy' the message instead. */
export function afterFailure(code) {
  if (code === 'cloudSessionGone') return 'refuse';
  return code === 'cloudSendUnknown' ? 'check' : 'copy';
}

/** The destinations with how each one's drafts go as `by`; agents on this Mac are always sent to. */
export function withDelivery(destinations, review, { found }) {
  return destinations.map(({ session, keys }) => {
    const held = draftsOf(review).filter(({ key }) => keys.includes(key));
    return { session, keys, by: session === null ? 'send' : delivery(held, { found }) };
  });
}

/** One Send Review's destinations in order: those sent to, then one to copy for, as the clipboard holds one message; `waits` when more are left. */
export function deliveries(destinations) {
  const copies = destinations.filter(({ by }) => by === 'copy');
  return { steps: [...destinations.filter(({ by }) => by !== 'copy'), ...copies.slice(0, 1)], waits: copies.length > 1 };
}

/** The Send button's text and tooltip for the destinations. */
export function sendLabel(destinations, words) {
  const texts = words.review;
  const count = destinations.reduce((total, { keys }) => total + keys.length, 0);
  if (count === 0) return { text: 'Send Review', title: '' };
  if (destinations.length === 1 && destinations[0].by === 'copy') return { text: texts.copyAndOpen, title: '' };
  if (destinations.length === 1) return { text: fill(destinations[0].session === null ? texts.send : texts.sendToCloud, { count }), title: '' };
  const counts = destinations.map(({ session, keys }) => fill(session === null ? texts.countToLocal : texts.countToCloud, { count: keys.length }));
  return { text: fill(texts.send, { count }), title: counts.join(', ') };
}

/** The notice after a Send Review, from each destination's `Sent`: { text, failure, action, session }, the action's session; null when nothing was sent. */
export function sendNotice(results, words, { waits = false } = {}) {
  if (results.length === 0) return null;
  const texts = words.review;
  const [failed, delivered] = [results.filter(({ error }) => error !== null), results.filter(({ error }) => error === null)];
  const cloud = delivered.filter(({ session, by }) => session !== null && by !== 'copy');
  const copied = delivered.find(({ by }) => by === 'copy');
  const local = delivered.find(({ session }) => session === null);
  if (local !== undefined && results.length === 1) {
    return { text: fill(texts.reviewSent, { sentence: CHECK_COMMENTS }), failure: false, action: 'copySentence', session: null };
  }
  const unstored = delivered.filter((result) => result.unstored !== null).map((result) => fill(texts.cloudNotStored, { error: result.unstored }));
  const parts = [
    ...(cloud.length === 0 ? [] : [fill(texts.cloudSent, { count: cloud.reduce((total, { count }) => total + count, 0) })]),
    ...(cloud.some(({ screenshots }) => screenshots) ? [texts.screenshotsNotSent] : []),
    ...(local === undefined ? [] : [fill(texts.localSent, { count: local.count })]),
    ...(copied === undefined ? [] : [copiedText(copied, texts)]),
    ...(copied !== undefined && waits ? [texts.nextSession] : []),
    ...unstored,
    ...failed.map((result) => failureText(result, { alone: results.length === 1, texts })),
  ];
  const failure = failed.length > 0 || unstored.length > 0 || copied?.unopened != null;
  return { text: [...new Set(parts)].join(' '), failure, ...noticeAction({ copied, failed, cloud }) };
}

function copiedText({ count, unopened }, texts) {
  return unopened == null ? fill(texts.cloudCopied, { count }) : fill(texts.cloudCopiedUnopened, { count, error: withoutStop(unopened) });
}

function failureText({ session, by, error, then }, { alone, texts }) {
  if (session === null) return fill(alone ? texts.reviewNotSent : texts.localNotSent, { error });
  if (by === 'copy') return fill(texts.cloudNotCopied, { error });
  if (then === 'refuse') return fill(texts.cloudSessionGone, { error: withoutStop(error) });
  return fill(then === 'check' ? texts.cloudUnknown : texts.cloudNotSent, { error });
}

// a copied message's attachments come first, since copying another message would replace it before they're pasted
function noticeAction({ copied, failed, cloud }) {
  if (copied?.noun != null) return { action: 'copyAttachments', session: copied.session };
  const failure = failed.find(({ then }) => then === 'check' || then === 'copy');
  if (failure !== undefined) return { action: failure.then === 'check' ? 'openSession' : 'copyAndOpen', session: failure.session };
  return cloud.length === 0 ? { action: null, session: null } : { action: 'openSession', session: cloud[0].session };
}

function withoutStop(error) {
  return error.replace(/\.$/, '');
}

function draftsOf(review) {
  return review === null ? [] : drafts(review);
}
