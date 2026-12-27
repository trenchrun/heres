/** Decisions for Copy as message: which comments a copy takes, and the Markdown message an agent's chat box gets for them. */

import { reviewCode } from './reply-lines.js';
import { holdsWork, numberDrafts, sendRefusal } from './review.js';

/** The sentence that makes an MCP agent read the review, as `read_reviews`' description names it. */
export const CHECK_COMMENTS = 'Check my Heres comments';
const OPENING = 'The user wrote these review comments in Heres, their Git client. Make the change each one asks for, then say by number what you did.';
const PUSH = 'Commit the changes and push your branch: the user sees them in Heres from there.';
const MAX_DIFF_LINES = 20;
const MAX_VALUE_ROWS = 20;
const SHORT_HASH = 7;
const ONE = { screenshots: 'Screenshot', pictures: 'Picture' };
const SEVERAL = { screenshots: 'Screenshots', pictures: 'Pictures', images: 'Images' };

/** The comments Copy as message takes: the drafts once numbered, else the sent ones without a reply; { review, comments, numbered }, or { refusal }. */
export function messageComments(review, editor) {
  if (holdsWork(editor)) return { refusal: sendRefusal(review, editor) };
  if (review !== null && review.comments.some((comment) => comment.number === null)) {
    const numbered = numberDrafts(review);
    const sent = new Set(numbered.sent);
    const comments = numbered.review.comments.filter((comment) => sent.has(comment.number)).sort((a, b) => a.number - b.number);
    return { review: numbered.review, comments, numbered: true };
  }
  const unreplied = (review?.comments ?? []).filter((comment) => comment.reply === null).sort((a, b) => a.number - b.number);
  if (unreplied.length === 0) return { refusal: 'Write a comment to copy it as a message.' };
  return { review, comments: unreplied, numbered: false };
}

/** The message for `comments`: { text, attachments, noun }, its files in order and their kind; `cloud` asks for a push, naming files only if `attached`. */
export function reviewMessage(comments, { review, instructions, subjects, cloud = false, attached = !cloud }) {
  const attachments = [];
  const kinds = new Set();
  const attach = (kind, path) => {
    kinds.add(kind);
    return `${ONE[kind]} ${attachments.push(path)}`;
  };
  const blocks = comments.map((comment) => {
    const lines = [heading(comment, subjects)];
    if (comment.page != null) lines.push(`Page: \`${comment.page}\``);
    if (comment.element != null) lines.push(`Element: \`${comment.element.path}\``);
    const part = partLine(comment);
    if (part !== null) lines.push(comment.side === 'old' ? `${part} of the old version` : part);
    if (comment.values != null) lines.push(...valuesBlock(comment.values));
    if (comment.quote != null) lines.push(`${comment.side === 'old' ? 'Removed text' : 'Text'}: “${comment.quote}”`);
    if (attached && comment.screenshot != null) lines.push(attach('screenshots', comment.screenshot));
    if (attached && comment.picture != null) {
      const marked = comment.picture.rect === null ? '' : ', the area they mean outlined in red';
      lines.push(`${attach('pictures', comment.picture.path)}, added by the user${marked}`);
    }
    if (comment.diffLines?.length > 0) lines.push(...diffBlock(comment.diffLines));
    lines.push(...comment.text.split('\n').map((line) => `> ${line}`));
    return lines.join('\n');
  });
  const opening = [OPENING, instructions, cloud ? PUSH : null].filter((sentence) => sentence != null).join(' ');
  const parts = [opening, replyRequest(review, comments[0].number), ...blocks];
  const noun = kinds.size > 1 ? 'images' : ([...kinds][0] ?? null);
  if (attachments.length === 1) parts.push(`${ONE[noun]} 1 follows as an attachment.`);
  if (attachments.length > 1) parts.push(`${SEVERAL[noun]} 1 to ${attachments.length} follow as attachments, in that order.`);
  return { text: parts.join('\n\n'), attachments, noun };
}

function replyRequest(review, number) {
  return 'When a commit makes the change a comment asks for, add a line for that comment at the end of its message, '
    + 'before your usual trailers and without a blank line between them: '
    + `\`Heres-Reply: ${reviewCode(review)}-${number} <what you changed, in one plain sentence>\`, where ${number} is the comment's number.`;
}

function heading(comment, subjects) {
  const where = [];
  if (comment.file != null) where.push(`\`${comment.file}\``);
  if (comment.lines != null) {
    const { side, start, end } = comment.lines;
    where.push(`${start === end ? `line ${start}` : `lines ${start}–${end}`}${side === 'old' ? ' of the old version' : ''}`);
  }
  where.push(`in ${place(comment, subjects)}`);
  return `**${comment.number}.** ${where.join(', ')}`;
}

function place(comment, subjects) {
  const short = (hash) => hash.slice(0, SHORT_HASH);
  if (comment.base != null && comment.uncommitted) return `the working tree against \`${short(comment.base)}\``;
  if (comment.base != null) return `commits \`${short(comment.base)}..${short(comment.commit)}\``;
  if (comment.uncommitted) return 'the uncommitted changes';
  const subject = subjects.get(comment.commit);
  return `commit \`${short(comment.commit)}\`${subject == null || subject === '' ? '' : ` (“${subject}”)`}`;
}

function partLine(comment) {
  if (comment.sheet != null && comment.range != null) return `Cells ${comment.range} on sheet “${comment.sheet}”`;
  if (comment.sheet != null) return `Sheet “${comment.sheet}”`;
  if (comment.range != null) return `Cells ${comment.range}`;
  if (comment.setting != null) return `Setting \`${JSON.stringify(comment.setting)}\``;
  if (comment.cell != null) return `Notebook cell ${comment.cell}${comment.cellId == null ? '' : ` (id \`${comment.cellId}\`)`}`;
  if (comment.paragraph != null) return `Paragraph ${comment.paragraph}`;
  if (comment.pdfPage != null) return `PDF page ${comment.pdfPage}`;
  if (comment.slide != null) return `Slide ${comment.slide}`;
  return null;
}

function diffBlock(diffLines) {
  const kept = diffLines.slice(0, MAX_DIFF_LINES).map((line) => `${line.kind}${line.text}`);
  if (diffLines.length > MAX_DIFF_LINES) kept.push('…');
  return fenced(kept, 'diff');
}

function valuesBlock(values) {
  const kept = values.slice(0, MAX_VALUE_ROWS).map((row) => row.join('\t'));
  if (values.length > MAX_VALUE_ROWS) kept.push('…');
  return fenced(kept, '');
}

/** The lines in a Markdown code block, fenced by one backtick more than their longest run, and at least three. */
export function fenced(lines, info) {
  const longest = Math.max(0, ...lines.flatMap((line) => line.match(/`+/g) ?? []).map((run) => run.length));
  const fence = '`'.repeat(Math.max(3, longest + 1));
  return [`${fence}${info}`, ...lines, fence];
}
