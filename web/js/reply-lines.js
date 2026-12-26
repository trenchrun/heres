/** Reply lines in commit messages, such as `Heres-Reply: 1f3a-3 Made the heading friendlier`: reading them, and the replies a review takes from them. */

import { cutText } from './review.js';

/** @typedef {{ hash: string, time: number, message: string }} ReplyCommit */
/** @typedef {{ code: string, number: number, text: string }} ReplyLine */

const COMMIT_FIELDS = 3;
const FULL_HASH = /^(?:[0-9a-f]{40}|[0-9a-f]{64})$/;
const REPLY = /^heres-reply:\s*([0-9a-f]{4})-(\d{1,9})\s+(\S.*)$/is;
const CONTINUATION = /^[ \t]+\S/;
const MAX_TEXT = 2000;
// how far the commits' clocks may be behind this Mac's
const CLOCK_MARGIN = 24 * 60 * 60;

/** The code a review's reply lines carry: the first 4 characters of its id, in lowercase. */
export function reviewCode(id) {
  return id.slice(0, 4).toLowerCase();
}

/** The `commitReplies` params for a review whose first comment was numbered at `numberedAt`, in milliseconds; null when no sent comment lacks a reply. */
export function repliesParams(review) {
  if (!review?.comments.some((comment) => comment.number !== null && comment.reply === null)) return null;
  return { code: reviewCode(review.id), since: Math.floor(review.numberedAt / 1000) - CLOCK_MARGIN };
}

/** Reads the `commitReplies` reply into its commits, in reply order; throws naming what was expected. */
export function parseCommitReplies({ log }) {
  if (log === '') return [];
  if (!log.endsWith('\0')) throw malformed('output ending in NUL');
  const fields = log.slice(0, -1).split('\0');
  if (fields.length % COMMIT_FIELDS !== 0) throw malformed(`groups of ${COMMIT_FIELDS} NUL-separated fields, got ${fields.length} fields`);
  const commits = [];
  for (let at = 0; at < fields.length; at += COMMIT_FIELDS) {
    const [hash, time, message] = fields.slice(at, at + COMMIT_FIELDS);
    if (!FULL_HASH.test(hash)) throw malformed(`a full commit hash, got ${JSON.stringify(hash)}`);
    if (!/^\d+$/.test(time)) throw malformed(`a Unix time in seconds for ${hash}, got ${JSON.stringify(time)}`);
    commits.push({ hash, time: Number(time), message });
  }
  return commits;
}

/** A message's reply lines to any review, the last one for each comment, and `rest`: the message without any of them. */
export function replyLines(message) {
  const lines = new Map();
  const rest = [];
  const source = message.split('\n');
  let removed = false;
  for (let index = 0; index < source.length; index++) {
    const reply = readReply(source[index]);
    if (reply === null) {
      if (removed && isBlank(source[index]) && isBlank(rest.at(-1) ?? '')) continue;
      rest.push(source[index]);
      removed = false;
      continue;
    }
    const texts = [reply.text];
    while (CONTINUATION.test(source[index + 1] ?? '')) texts.push(source[++index].trim());
    const key = `${reply.code}-${reply.number}`;
    // deleted first, so a comment's last line also takes its place in the order
    lines.delete(key);
    lines.set(key, { ...reply, text: cutText(texts.join(' '), MAX_TEXT) });
    while (rest.length > 1 && isBlank(rest.at(-1)) && isBlank(rest.at(-2))) rest.pop();
    removed = true;
  }
  while (rest.length > 0 && isBlank(rest.at(-1))) rest.pop();
  return { lines: [...lines.values()], rest: rest.join('\n') };
}

/** The replies to a review in the commits not yet `applied`, oldest first: a batch per commit as `applyReplies` takes it, and those commits' hashes. */
export function newReplies(review, commits, applied) {
  const code = reviewCode(review.id);
  const known = new Set(applied);
  const batches = [];
  const hashes = [];
  // the log lists a commit before its parents, so reversing orders commits of the same second
  for (const { hash, message } of [...commits].reverse().sort((a, b) => a.time - b.time)) {
    if (known.has(hash)) continue;
    const lines = replyLines(message).lines.filter((line) => line.code === code);
    if (lines.length === 0) continue;
    batches.push({ review: review.id, replies: lines.map(({ number, text }) => ({ comment: number, text, addressed: true })) });
    hashes.push(hash);
  }
  return { batches, hashes };
}

function readReply(line) {
  const match = REPLY.exec(line);
  if (match === null || Number(match[2]) === 0) return null;
  return { code: match[1].toLowerCase(), number: Number(match[2]), text: match[3].trim() };
}

function isBlank(line) {
  return line.trim() === '';
}

function malformed(expected) {
  return new Error(`parseCommitReplies: expected ${expected}`);
}
