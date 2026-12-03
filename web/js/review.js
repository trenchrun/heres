/** Decisions for the user's review: the comments it holds, where their lines are now, and what is sent to and received from the agent. */

import { selectedLines } from './diff-selection.js';
import { noteLabel, notesByPane, placeNotes } from './notes.js';

/** @typedef {{ kind: ' ' | '-' | '+', old: number | null, new: number | null, text: string }} Line */
/** @typedef {{ side: 'old' | 'new', start: number, end: number }} Lines */
/** @typedef {{ key: number, number: number | null, commit?: string, uncommitted?: true, base?: string, file: string,
               lines?: Lines, diffLines?: Line[], text: string, reply: { text: string, addressed: boolean } | null }} Comment */
/** @typedef {{ id: string, comments: Comment[], nextKey: number }} Review */
/** @typedef {{ state: 'inPlace' | 'moved', lines: Lines } | { state: 'outdated' } | { state: 'file' } | { state: 'unknown' }} Located */
/** @typedef {{ key: number | null, text: string }} Editor */

const MAX_COMMENTS = 100;
const MAX_TEXT = 2000;
const NUMBER = { old: 'oldLine', new: 'newLine' };
// blank as Swift's Character.isWhitespace has it, which Note.checkText uses
const BLANK = /^\p{White_Space}*$/u;

/** Makes a comment's place, file and lines from the selected rows of a shown file's diff, or the notice refusing it; no rows make it a file comment. */
export function commentFromSelection(shown, change, file, { positions, column }) {
  if (shown == null || change == null) return { refused: 'Select a file or lines in its diff to comment on them.' };
  if (shown.kind === 'commit' && shown.parent !== shown.firstParent) return { refused: 'Comments on a merge go on its diff with its first parent.' };
  const fields = { ...place(shown), file: change.path };
  if (positions.length === 0) return { fields };
  if (new Set(positions.map(({ hunk }) => hunk)).size > 1) return { refused: 'Select lines within one hunk to comment on them.' };
  const { lines, truncated } = selectedLines(file, positions);
  if (truncated) return { refused: 'Select at most 400 lines to comment on them.' };
  // the split layout's column, else the new side unless every line is a removed one
  const side = column ?? (lines.some((line) => line.new !== null) ? 'new' : 'old');
  const numbers = lines.map((line) => line[side]).filter((number) => number !== null);
  return { fields: { ...fields, lines: { side, start: numbers[0], end: numbers.at(-1) }, diffLines: lines } };
}

/** The notice refusing a new comment: the review is full, or the editor holds text; null when one can be added. */
export function addRefusal(review, editor) {
  if ((review?.comments.length ?? 0) >= MAX_COMMENTS) return 'A review holds at most 100 comments. Close this one to start another.';
  if (holdsText(editor)) return "Finish the comment you're writing first.";
  return null;
}

/** The notice refusing Send Review: the editor holds text, or there are no drafts; null when it can be sent. */
export function sendRefusal(review, editor) {
  if (holdsText(editor)) return "Finish the comment you're writing first.";
  if (review === null || drafts(review).length === 0) return 'Write a comment to send a review.';
  return null;
}

/** The notice refusing to edit draft `key`: the editor holds text for another comment; null when it can be edited. */
export function editRefusal(editor, key) {
  return holdsText(editor) && editor.key !== key ? "Finish the comment you're writing first." : null;
}

/** Whether an editor is open with text that isn't blank. */
export function holdsText(editor) {
  return editor != null && !BLANK.test(editor.text);
}

/** The notice about replies taken: the comments replied to, a review the window closed, and numbers the review hasn't sent; empty for none. */
export function repliesNotice(outcomes) {
  const numbers = (key) => [...new Set(outcomes.flatMap((outcome) => outcome[key]))].sort((a, b) => a - b);
  const [applied, unknown] = [numbers('applied'), numbers('unknown')];
  const parts = [];
  if (applied.length > 0) parts.push(`Your agent replied to ${commentsText(applied)}.`);
  if (outcomes.some((outcome) => outcome.closed)) parts.push('Your agent replied to a review you closed.');
  if (unknown.length > 0) parts.push(`Your agent replied to ${commentsText(unknown)}, which ${unknown.length === 1 ? "isn't" : "aren't"} in your review.`);
  return parts.join(' ');
}

/** The notice refusing a comment's text: blank, or past 2,000 UTF-16 code units; null when it can be saved. */
export function checkText(text) {
  if (BLANK.test(text)) return 'Write a comment first.';
  if (text.length > MAX_TEXT) return 'Shorten the comment to 2,000 characters.';
  return null;
}

/** Adds a draft with a comment's fields and text, starting a review with an id from `newId` when there is none; its own key, number and reply win. */
export function addDraft(review, fields, text, newId) {
  const current = review ?? { id: newId(), comments: [], nextKey: 1 };
  const comment = { ...fields, key: current.nextKey, number: null, text, reply: null };
  return { ...current, comments: [...current.comments, comment], nextKey: current.nextKey + 1 };
}

/** Replaces a draft's text, never a sent comment's. */
export function updateDraft(review, key, text) {
  checkDraft(review, key);
  return { ...review, comments: review.comments.map((comment) => (comment.key === key ? { ...comment, text } : comment)) };
}

/** Removes a draft, never a sent comment; null when the review is left without comments. */
export function deleteDraft(review, key) {
  checkDraft(review, key);
  const comments = review.comments.filter((comment) => comment.key !== key);
  return comments.length === 0 ? null : { ...review, comments };
}

/** Finds a comment's lines in a file's diff now: at their numbers, else the run of their text on their side nearest them, else outdated. */
export function locateComment(file, comment) {
  if (comment.lines == null) return { state: 'file' };
  if (file.hunks.length === 0) return { state: 'unknown' };
  const { side } = comment.lines;
  const number = NUMBER[side];
  const quoted = comment.diffLines.filter((line) => line[side] !== null);
  const runs = file.hunks.map((hunk) => hunk.lines.filter((line) => line[number] !== null));
  const shown = new Map(runs.flat().map((line) => [line[number], line.text]));
  if (quoted.every((line) => shown.get(line[side]) === line.text)) return { state: 'inPlace', lines: comment.lines };

  const first = quoted[0][side];
  let nearest = null;
  for (const lines of runs) {
    for (let at = 0; at + quoted.length <= lines.length; at++) {
      if (!quoted.every((line, offset) => lines[at + offset].text === line.text)) continue;
      const [start, end] = [lines[at][number], lines[at + quoted.length - 1][number]];
      if (nearest === null || Math.abs(start - first) < Math.abs(nearest.start - first)) nearest = { side, start, end };
    }
  }
  return nearest === null ? { state: 'outdated' } : { state: 'moved', lines: nearest };
}

/** Places a file's comments in its diff: under the last of their located lines, else at the top; `rows` is false when the diff shows no rows. */
export function placeComments(file, comments, rows) {
  const top = [];
  const located = [];
  for (const comment of comments) {
    const where = rows ? locateComment(file, comment) : { state: 'unknown' };
    if (where.state === 'inPlace' || where.state === 'moved') located.push({ lines: where.lines, comment, located: where });
    else top.push({ comment, located: where });
  }
  // located lines are rows of the diff, so placeNotes puts none of them at the top
  const under = new Map();
  for (const [key, entries] of placeNotes(file, located, true).under) {
    under.set(key, entries.map(({ note, side }) => ({ comment: note.comment, located: note.located, side })));
  }
  return { top, under };
}

/** Sorts comments into the details pane's (on a file the changes don't list) and each listed file's, as `notesByPane` sorts notes. */
export function commentsByPane(comments, changes) {
  return notesByPane(comments, changes);
}

/** Names where a comment is, for its card: its current lines under them, else the lines it was written on. */
export function commentLabel(comment, { placement, kind, located }) {
  const lines = placement === 'under' ? located.lines : comment.lines;
  return noteLabel({ ...comment, lines }, { placement, kind, inDiff: true });
}

/** Counts the review's drafts and sent comments, and the sent ones the agent addressed or answered without addressing. */
export function reviewCounts(review) {
  const counts = { drafts: 0, sent: 0, addressed: 0, answered: 0 };
  for (const comment of review.comments) {
    if (comment.number === null) counts.drafts++;
    else counts.sent++;
    if (comment.reply?.addressed === true) counts.addressed++;
    if (comment.reply?.addressed === false) counts.answered++;
  }
  return counts;
}

/** Lists the non-zero counts, such as "1 draft · 3 sent · 1 addressed". */
export function countsText({ drafts, sent, addressed, answered }) {
  const parts = [
    [drafts, drafts === 1 ? 'draft' : 'drafts'],
    [sent, 'sent'],
    [addressed, 'addressed'],
    [answered, 'answered'],
  ];
  return parts
    .filter(([count]) => count > 0)
    .map(([count, word]) => `${count} ${word}`)
    .join(' · ');
}

/** The keys of the review's comments in stepping order: sent ones by number, then drafts in the order written. */
export function stepOrder(review) {
  return [...sentComments(review), ...drafts(review)].map((comment) => comment.key);
}

/** Numbers the drafts after the sent comments, in the order written, and returns the numbers given. */
export function numberDrafts(review) {
  let next = Math.max(0, ...review.comments.map((comment) => comment.number ?? 0));
  const numbers = new Map(drafts(review).map((comment) => [comment.key, ++next]));
  const comments = review.comments.map((comment) => (numbers.has(comment.key) ? { ...comment, number: numbers.get(comment.key) } : comment));
  return { review: { ...review, comments }, sent: [...numbers.values()] };
}

/** Sets a batch's replies on the sent comments they name, replacing earlier ones; `closed` when the batch is for another review or none. */
export function applyReplies(review, batch) {
  if (review === null || review.id !== batch.review) return { review, applied: [], unknown: [], closed: true };
  const replies = new Map();
  const unknown = [];
  for (const { comment, text, addressed } of batch.replies) {
    if (review.comments.some((candidate) => candidate.number === comment)) replies.set(comment, { text, addressed });
    else unknown.push(comment);
  }
  const comments = review.comments.map((comment) => (replies.has(comment.number) ? { ...comment, reply: replies.get(comment.number) } : comment));
  return { review: { ...review, comments }, applied: [...replies.keys()], unknown, closed: false };
}

/** The bridge's review: its id and sent comments, without page-only and absent fields; null while nothing is sent. */
export function reviewParams(review) {
  const sent = review === null ? [] : sentComments(review);
  if (sent.length === 0) return null;
  const coded = ({ key, ...fields }) => Object.fromEntries(Object.entries(fields).filter(([, value]) => value != null));
  return { id: review.id, comments: sent.map(coded) };
}

/** The comments closing would lose: the drafts, and a new comment while the editor holds text. */
export function unsentCount(review, editor) {
  const count = review === null ? 0 : drafts(review).length;
  return editor?.key === null && holdsText(editor) ? count + 1 : count;
}

function place(shown) {
  if (shown.kind === 'commit') return { commit: shown.hash };
  if (shown.kind === 'uncommitted') return { uncommitted: true };
  return shown.head === null ? { base: shown.base, uncommitted: true } : { base: shown.base, commit: shown.head };
}

function commentsText(numbers) {
  if (numbers.length === 1) return `comment ${numbers[0]}`;
  return `comments ${numbers.slice(0, -1).join(', ')} and ${numbers.at(-1)}`;
}

function checkDraft(review, key) {
  if (!review.comments.some((comment) => comment.key === key && comment.number === null)) {
    throw new Error(`No draft with key ${key}: expected a draft of the review, which sent comments aren't.`);
  }
}

function sentComments(review) {
  return review.comments.filter((comment) => comment.number !== null).sort((a, b) => a.number - b.number);
}

function drafts(review) {
  return review.comments.filter((comment) => comment.number === null).sort((a, b) => a.key - b.key);
}
