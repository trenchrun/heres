/** Decisions for the user's review: the comments it holds, where their lines are now, and what is sent to and received from the agent. */

import { lineRange, selectedLines } from './diff-selection.js';
import { noteLabel, notesByPane, placeNotes } from './notes.js';
import { pictureFiles, samePicture } from './pictures.js';
import { pathLabels } from './settings-diff.js';
import { fill } from './words.js';

/** @typedef {import('./pictures.js').Picture} Picture */
/** @typedef {{ kind: ' ' | '-' | '+', old: number | null, new: number | null, text: string }} Line */
/** @typedef {{ side: 'old' | 'new', start: number, end: number }} Lines */
/** @typedef {{ key: number, number: number | null, commit?: string, uncommitted?: true, base?: string, file?: string,
               lines?: Lines, diffLines?: Line[], quote?: string, side?: 'old' | 'new', page?: string, element?: { path: string, html: string },
               sheet?: string, range?: string, values?: string[][], setting?: (string | number)[], cell?: number, cellId?: string,
               paragraph?: number, pdfPage?: number, slide?: number, screenshot?: string, picture?: Picture, head?: string, session?: string, text: string,
               reply: { text: string, addressed: boolean } | null }} Comment
             file: absent on a page the site's server built; head: the HEAD an uncommitted comment was written on, kept by the page only;
             session: the cloud session it was sent to */
/** @typedef {{ id: string, comments: Comment[], nextKey: number }} Review */
/** @typedef {{ state: 'inPlace' | 'moved', lines: Lines } | { state: 'outdated' } | { state: 'file' } | { state: 'page' } | { state: 'unknown' }} Located */
/** @typedef {{ key: number | null, place: Comment, text: string, picture: Picture | null, written: string[], busy: 'adding' | 'saving' | null }} Editor
             place: the comment it edits, or the new one's place; written: the picture files written while it is open */

/** The most UTF-16 code units a comment's quote has. */
export const MAX_QUOTE = 1000;
/** The most UTF-16 code units an element's path or HTML has. */
export const MAX_ELEMENT_FIELD = 500;
/** The notice refusing a comment on more than 400 lines. */
export const TOO_MANY_LINES = 'Select at most 400 lines to comment on them.';

const MAX_COMMENTS = 100;
const MAX_TEXT = 2000;
const ELLIPSIS = '…';
const NUMBER = { old: 'oldLine', new: 'newLine' };
// blank as Swift's Character.isWhitespace has it, which Note.checkText uses
const BLANK = /^\p{White_Space}*$/u;

/** Makes a comment's place, file and lines from the selected rows of a shown file's diff, or the notice refusing it; no rows make it a file comment. */
export function commentFromSelection(shown, change, file, { positions, column }, words) {
  if (change == null) return { refused: words.review.select };
  const placed = placeFields(shown, words);
  if (placed.refused !== undefined) return placed;
  const fields = { ...placed.fields, file: change.path };
  if (positions.length === 0) return { fields };
  if (new Set(positions.map(({ hunk }) => hunk)).size > 1) return { refused: 'Select lines within one hunk to comment on them.' };
  const { lines, truncated } = selectedLines(file, positions);
  if (truncated) return { refused: TOO_MANY_LINES };
  return { fields: { ...fields, lines: lineRange(lines, column), diffLines: lines } };
}

/** The lines and diffLines of a whole-file patch's hunk rows on a side; null for none or more than 400 lines. */
export function lineFields(file, rows, side) {
  const { lines, truncated } = selectedLines(file, rows.map((index) => ({ hunk: 0, index })));
  const range = truncated ? null : lineRange(lines, side);
  return range === null ? null : { lines: range, diffLines: lines };
}

/** A comment's place fields from what's shown, or the notice refusing a comment there: nothing shown, or a merge against another parent. */
export function placeFields(shown, words) {
  if (shown == null) return { refused: words.review.select };
  if (shown.kind === 'commit' && shown.parent !== shown.firstParent) return { refused: words.review.merge };
  return { fields: place(shown) };
}

/** The notice refusing a new comment: the review is full, or the editor holds work; null when one can be added. */
export function addRefusal(review, editor) {
  if ((review?.comments.length ?? 0) >= MAX_COMMENTS) return 'A review holds at most 100 comments. Close this one to start another.';
  if (holdsWork(editor)) return "Finish the comment you're writing first.";
  return null;
}

/** The notice refusing Send Review: the editor holds work, or there are no drafts; null when it can be sent. */
export function sendRefusal(review, editor) {
  if (holdsWork(editor)) return "Finish the comment you're writing first.";
  if (review === null || drafts(review).length === 0) return 'Write a comment to send a review.';
  return null;
}

/** The notice refusing to edit draft `key`: the editor holds work for another comment; null when it can be edited. */
export function editRefusal(editor, key) {
  return holdsWork(editor) && editor.key !== key ? "Finish the comment you're writing first." : null;
}

/** Whether an editor is open with text that isn't blank. */
export function holdsText(editor) {
  return editor != null && !BLANK.test(editor.text);
}

/** Whether the editor's picture isn't its comment's: added, marked again or removed. */
export function pictureChanged(editor) {
  return !samePicture(editor.picture ?? null, editor.place?.picture ?? null);
}

/** Whether an editor is open with unfinished work: text that isn't blank, or a changed picture. */
export function holdsWork(editor) {
  return editor != null && (holdsText(editor) || pictureChanged(editor));
}

/** Whether Esc cancels the editor: its text is blank or unchanged, and its picture is unchanged. */
export function cancelsOnEscape(editor) {
  return (!holdsText(editor) || editor.text === editor.place.text) && !pictureChanged(editor);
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

/** Replaces a draft's text and its picture, null removing it and undefined keeping it; never a sent comment's. */
export function updateDraft(review, key, text, picture) {
  checkDraft(review, key);
  const updated = ({ picture: current = null, ...comment }) => {
    const kept = picture === undefined ? current : picture;
    return { ...comment, text, ...(kept === null ? {} : { picture: kept }) };
  };
  return { ...review, comments: review.comments.map((comment) => (comment.key === key ? updated(comment) : comment)) };
}

/** Removes a draft, never a sent comment; null when the review is left without comments. */
export function deleteDraft(review, key) {
  checkDraft(review, key);
  const comments = review.comments.filter((comment) => comment.key !== key);
  return comments.length === 0 ? null : { ...review, comments };
}

/** Finds a comment's lines in a file's diff now: at their numbers, else the run of their text on their side nearest them, else outdated; or on its page. */
export function locateComment(file, comment) {
  if (comment.page != null) return { state: 'page' };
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
    const where = rows || comment.page != null ? locateComment(file, comment) : { state: 'unknown' };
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

/** Names where a comment is, for its card: its current lines under them, else the lines it was written on; a page comment by its page. */
export function commentLabel(comment, { placement, kind, located }, words) {
  if (placement === 'margin' && comment.file != null && (comment.quote != null || comment.element != null)) {
    return comment.lines == null ? comment.file : `${comment.file} · ${noteLabel(comment, { placement: 'under' }, words)}`;
  }
  const part = partLabel(comment, words);
  if (part !== null) {
    // a Word comment beside its quote is named by its file, as a quote in the margin is
    if (placement === 'beside' && comment.quote != null) return comment.file;
    return placement === 'details' ? `${noteLabel({ ...comment, lines: null }, { placement, kind }, words)} · ${part}` : part;
  }
  if (comment.page != null) {
    const lines = comment.lines == null ? '' : ` · ${noteLabel(comment, { placement: 'under' }, words).replace(/^./, (first) => first.toLowerCase())}`;
    const page = `${fill(words.review.onPage, { page: comment.page })}${lines}`;
    return placement === 'details' ? `${noteLabel({ ...comment, lines: null }, { placement, kind }, words)} · ${page}` : page;
  }
  const lines = placement === 'under' ? located.lines : comment.lines;
  return noteLabel({ ...comment, lines }, { placement, kind, inDiff: true }, words);
}

/** A comment's place in a file view as a card names it, such as "Budget · B4:C6" or "Slide 4"; null for a comment without a part. */
export function partLabel(comment, words) {
  if (comment.sheet != null || comment.range != null) return [comment.sheet, comment.range].filter((name) => name != null).join(' · ');
  if (comment.setting != null) {
    const path = comment.setting.map((segment) => (typeof segment === 'number' ? { index: segment } : { key: segment }));
    return pathLabels(path, words).join(words.settings.separator);
  }
  if (comment.cell != null) return fill(words.review.onCell, { cell: comment.cell });
  if (comment.paragraph != null) return fill(words.review.onParagraph, { paragraph: comment.paragraph });
  if (comment.pdfPage != null) return fill(words.review.onPdfPage, { page: comment.pdfPage });
  if (comment.slide != null) return fill(words.review.onSlide, { slide: comment.slide });
  return null;
}

/** A quote as comments carry it: whitespace runs as one space, trimmed, cut at the last space before 1,000 code units with "…"; '' when blank. */
export function quoteText(raw) {
  const text = raw.replace(/\s+/g, ' ').trim();
  if (text.length <= MAX_QUOTE) return text;
  const space = text.lastIndexOf(' ', MAX_QUOTE - 1);
  return space === -1 ? cutText(text, MAX_QUOTE) : `${text.slice(0, space)}${ELLIPSIS}`;
}

/** A text cut to `limit` UTF-16 code units, the last kept character followed by "…" when cut. */
export function cutText(text, limit) {
  if (text.length <= limit) return text;
  let end = limit - 1;
  // a cut between an emoji's two code units keeps neither
  if (/[\uD800-\uDBFF]/.test(text[end - 1])) end--;
  return `${text.slice(0, end)}${ELLIPSIS}`;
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

/** Numbers the drafts, or those among `keys`, after the sent comments, in the order written, and returns the numbers given. */
export function numberDrafts(review, keys) {
  let next = Math.max(0, ...review.comments.map((comment) => comment.number ?? 0));
  const numbers = new Map(drafts(review).filter(({ key }) => keys?.includes(key) ?? true).map((comment) => [comment.key, ++next]));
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
  const coded = ({ key, head, picture, ...fields }) =>
    Object.fromEntries(Object.entries({ ...fields, picture: pictureParams(picture) }).filter(([, value]) => value != null));
  return { id: review.id, comments: sent.map(coded) };
}

/** Every file comments hold in the screenshots folder, for discarding them: their screenshots and their pictures' files, each once. */
export function screenshotPaths(comments) {
  const files = ({ screenshot, picture }) => [...(screenshot == null ? [] : [screenshot]), ...pictureFiles(picture ?? null)];
  return [...new Set(comments.flatMap(files))];
}

/** The comments not sent yet, in the order written. */
export function drafts(review) {
  return review.comments.filter((comment) => comment.number === null).sort((a, b) => a.key - b.key);
}

/** The comments closing would lose: the drafts, and a new comment while the editor holds work. */
export function unsentCount(review, editor) {
  const count = review === null ? 0 : drafts(review).length;
  return editor?.key === null && holdsWork(editor) ? count + 1 : count;
}

function place(shown) {
  if (shown.kind === 'commit') return { commit: shown.hash };
  if (shown.kind === 'uncommitted') return { uncommitted: true };
  return shown.head === null ? { base: shown.base, uncommitted: true } : { base: shown.base, commit: shown.head };
}

function pictureParams(picture) {
  if (picture == null) return null;
  return picture.rect === null ? { path: picture.path } : { path: picture.path, rect: picture.rect };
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
