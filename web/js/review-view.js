/** The review bar, which steps through the user's comments and sends or copies them, the comment cards the diff and details panes place, and the editor. */

import { markdownNodes } from './notes-view.js';
import { pictureAlt, pictureThumbnail } from './pictures-view.js';
import { cancelsOnEscape, checkText } from './review.js';

// the most CSS px high a picture shows in the editor and on a card
const EDITOR_PICTURE_HEIGHT = 160;
const CARD_PICTURE_HEIGHT = 120;
const QUOTE_CLASSES = { ' ': 'quote-context', '-': 'quote-del', '+': 'quote-add' };

/** Creates the review bar; `onStep` gets -1 or 1, and each other callback runs on its control. */
export function createReviewBar(root, { onStep, onShowCurrent, onSend, onCopy, onClose, onDiscard, onKeep }) {
  const title = element('span', 'review-title', 'Your review');
  const previous = button('review-step', '‹', 'Previous comment');
  const position = element('button', 'review-position');
  position.title = 'Show this comment again';
  const next = button('review-step', '›', 'Next comment');
  const counts = element('span', 'review-counts');
  const send = element('button', 'review-send');
  const copy = element('button', 'review-copy', 'Copy as Message');
  copy.title = "Copy the comments as a message to paste into an agent's chat";
  const question = element('span', 'review-question');
  const discard = element('button', 'review-discard', 'Discard');
  const keep = element('button', 'review-keep', 'Keep');
  const close = button('review-close', '×', 'Close the review');
  previous.addEventListener('click', () => onStep(-1));
  next.addEventListener('click', () => onStep(1));
  position.addEventListener('click', onShowCurrent);
  send.addEventListener('click', onSend);
  copy.addEventListener('click', onCopy);
  discard.addEventListener('click', onDiscard);
  keep.addEventListener('click', onKeep);
  close.addEventListener('click', onClose);
  // the buttons take no focus, so the log, a text selection or the editor keeps it
  for (const control of [previous, position, next, send, copy, discard, keep, close]) {
    control.addEventListener('mousedown', (event) => event.preventDefault());
  }
  const steps = element('div', 'review-steps');
  steps.append(previous, position, next);
  const confirm = element('div', 'review-confirm');
  confirm.append(question, discard, keep);
  root.classList.add('review-bar');
  root.setAttribute('aria-label', 'Your review');
  root.replaceChildren(title, steps, counts, send, copy, confirm, close);
  root.hidden = true;

  return {
    /** Shows the bar: comment `position` of `count` or none for null, the counts, `send`'s label, Copy while `copyable`, and `confirming`'s question. */
    show({ position: current, count, countsText, send: { text, title: tooltip, enabled }, copyable, confirming }) {
      position.textContent = current === null ? `${count} ${count === 1 ? 'comment' : 'comments'}` : `${current} of ${count}`;
      position.disabled = current === null;
      previous.disabled = count === 0 || (current !== null && current <= 1);
      next.disabled = count === 0 || (current !== null && current >= count);
      counts.textContent = countsText;
      send.textContent = text;
      send.title = tooltip;
      send.disabled = !enabled;
      question.textContent = confirming === null ? '' : `Discard ${confirming} unsent ${confirming === 1 ? 'comment' : 'comments'}?`;
      copy.disabled = !copyable;
      counts.hidden = send.hidden = copy.hidden = confirming !== null;
      confirm.hidden = confirming === null;
      root.hidden = false;
    },
    /** Hides the bar. */
    hide() {
      root.hidden = true;
    },
  };
}

/** Builds a comment's card, its quote or, when `quoted`, its lines quoted, and a preview `side`'s label when given; the callbacks get its key. */
export function commentCard(
  comment,
  { label, side = null, from = null, located, current, quoted, words, pictureURL, onSelect, onEdit, onDelete, onOpenPicture },
) {
  const card = element('div', current ? 'comment-card current' : 'comment-card');
  card.dataset.comment = String(comment.key);
  const header = element('div', 'comment-header');
  const [state, stateText] = commentState(comment, words);
  header.append(element('span', 'comment-title', comment.number === null ? 'Draft' : `Comment ${comment.number}`));
  if (side !== null) header.append(element('span', 'comment-side', side));
  header.append(
    element('span', 'comment-label', label),
    element('span', `comment-badge badge-${state}`, stateText),
  );
  if (comment.screenshot != null) {
    const screenshot = element('span', 'comment-screenshot', words.review.screenshot);
    screenshot.title = comment.screenshot;
    header.append(screenshot);
  }
  if (located.state === 'outdated') header.append(element('span', 'comment-badge badge-outdated', 'Outdated'));
  if (located.state === 'changedSince') header.append(element('span', 'comment-badge badge-outdated', words.review.changedSince));
  if (comment.number === null) {
    const actions = element('span', 'comment-actions');
    actions.append(action('Edit', () => onEdit(comment.key)), action('Delete', () => onDelete(comment.key)));
    header.append(actions);
  }
  card.append(header);
  if (from !== null) card.append(element('div', 'comment-from', from));
  if (comment.quote != null) card.append(element('div', comment.side === 'old' ? 'comment-quoted removed' : 'comment-quoted', `“${comment.quote}”`));
  else if (quoted && comment.diffLines !== undefined) card.append(quotedLines(comment.diffLines));
  const text = element('div', 'comment-text');
  text.append(...markdownNodes(comment.text));
  card.append(text);
  if (comment.picture != null) {
    const picture = thumbnail(comment.picture, { maxHeight: CARD_PICTURE_HEIGHT, pictureURL, words });
    picture.addEventListener('click', (event) => {
      event.stopPropagation();
      onOpenPicture(comment.key);
    });
    card.append(picture);
  }
  if (comment.reply !== null) {
    const reply = element('div', 'comment-reply');
    reply.append(element('div', 'comment-reply-from', 'Your agent:'), ...markdownNodes(comment.reply.text));
    card.append(reply);
  }
  card.addEventListener('click', () => onSelect(comment.key));
  return card;
}

/** Builds a comment's card, or the editor when `editor` edits it; `actions` holds both's callbacks, and its `onInput` also gets the editor. */
export function commentNode(comment, { label, side = null, from = null, located, current, quoted, editor, actions, words }) {
  if (editor === null || comment.key !== editor.key) return commentCard(comment, { label, side, from, located, current, quoted, words, ...actions });
  const { place, text, caret, focused, picture, busy } = editor;
  const onInput = (change) => actions.onInput(change, editor);
  const node = commentEditor({ label, place, text, caret, focused, picture, busy, words, ...actions, onInput });
  node.dataset.comment = String(comment.key);
  return node;
}

/** Builds the editor for a new comment or a draft; `onInput` gets its text, caret and focus as they change, `onSave` the text to save. */
export function commentEditor({ label, place, text, caret, focused, picture, busy, words, onInput, onSave, onCancel, onPastePicture, ...pictureActions }) {
  const editor = element('div', 'comment-editor');
  const area = element('textarea', 'comment-input');
  area.value = text;
  area.rows = 4;
  area.readOnly = busy === 'saving';
  area.placeholder = 'Write a comment for your agent';
  area.setAttribute('aria-label', 'Comment');
  const reason = element('div', 'comment-reason');
  const cancel = element('button', 'comment-cancel', 'Cancel');
  const save = element('button', 'comment-save', 'Save');
  save.title = 'Save the comment (⌘↩)';
  const buttons = element('div', 'comment-buttons');
  buttons.append(reason, cancel, save);
  editor.append(element('div', 'comment-header', label), area, pictureRow({ picture, busy, words, ...pictureActions }), buttons);

  const check = () => {
    const refusal = checkText(area.value);
    reason.textContent = refusal ?? '';
    save.disabled = refusal !== null || busy !== null;
  };
  const report = (hasFocus) => onInput({ text: area.value, caret: { start: area.selectionStart, end: area.selectionEnd }, focused: hasFocus });
  const trySave = () => {
    if (checkText(area.value) === null && busy === null) onSave(area.value);
  };
  area.addEventListener('input', () => {
    check();
    report(true);
  });
  for (const type of ['keyup', 'mouseup', 'focus']) area.addEventListener(type, () => report(true));
  // a redraw takes the editor out of the page, which mustn't count as the user leaving it
  area.addEventListener('blur', () => {
    if (area.isConnected) report(false);
  });
  area.addEventListener('paste', (event) => {
    const file = event.clipboardData?.files[0];
    if (file === undefined) return;
    event.preventDefault();
    onPastePicture(file);
  });
  area.addEventListener('keydown', (event) => {
    if (event.key === 'Enter' && event.metaKey && !event.shiftKey && !event.altKey && !event.ctrlKey) {
      event.preventDefault();
      trySave();
    } else if (event.key === 'Escape' && cancelsOnEscape({ place, picture, text: area.value })) {
      event.preventDefault();
      onCancel();
    }
  });
  save.addEventListener('click', trySave);
  cancel.addEventListener('click', onCancel);
  check();
  // the caller puts the editor in the page before focus can move into it
  if (focused) {
    queueMicrotask(() => {
      if (!area.isConnected) return;
      area.focus({ preventScroll: true });
      area.setSelectionRange(caret.start, caret.end);
    });
  }
  return editor;
}

// Add Picture…, or the picture with its controls; `busy` says what the user waits for
function pictureRow({ picture, busy, words, pictureURL, onAddPicture, onMarkPicture, onRemovePicture }) {
  const row = element('div', 'comment-picture-row');
  if (busy === 'adding') {
    row.append(element('span', 'comment-picture-busy', words.review.addingPicture));
    return row;
  }
  if (picture === null) {
    row.append(pictureControl(words.review.addPicture, onAddPicture, busy));
    return row;
  }
  const shown = thumbnail(picture, { maxHeight: EDITOR_PICTURE_HEIGHT, pictureURL, words });
  if (busy === null) {
    keepFocus(shown);
    shown.addEventListener('click', onMarkPicture);
  }
  const controls = element('div', 'comment-picture-controls');
  controls.append(
    pictureControl(picture.rect === null ? words.review.markArea : words.review.changeMark, onMarkPicture, busy),
    pictureControl(words.review.removePicture, onRemovePicture, busy),
  );
  if (busy === 'saving') controls.append(element('span', 'comment-picture-busy', words.review.savingPicture));
  row.append(shown, controls);
  return row;
}

function pictureControl(text, onClick, busy) {
  const node = element('button', 'comment-picture-control', text);
  node.disabled = busy !== null;
  keepFocus(node);
  node.addEventListener('click', onClick);
  return node;
}

// a click on the node leaves the focus in the editor's text
function keepFocus(node) {
  node.addEventListener('mousedown', (event) => event.preventDefault());
}

function thumbnail(picture, { maxHeight, pictureURL, words }) {
  return pictureThumbnail(picture, { url: pictureURL(picture.source), alt: pictureAlt(picture, words), maxHeight });
}

function commentState(comment, words) {
  if (comment.number === null) return ['draft', 'Draft'];
  if (comment.reply === null) return ['sent', comment.session == null ? 'Sent' : words.review.sentToCloud];
  return comment.reply.addressed ? ['addressed', 'Addressed'] : ['answered', 'Answered'];
}

function quotedLines(lines) {
  const quote = element('div', 'comment-quote');
  for (const line of lines) {
    const row = element('div', `comment-quote-row ${QUOTE_CLASSES[line.kind]}`);
    row.append(
      element('span', 'comment-quote-num', line.old === null ? '' : String(line.old)),
      element('span', 'comment-quote-num', line.new === null ? '' : String(line.new)),
      element('span', 'comment-quote-sign', line.kind.trim()),
      element('span', 'comment-quote-code', line.text),
    );
    quote.append(row);
  }
  return quote;
}

function action(text, onClick) {
  const node = element('button', 'comment-action', text);
  node.addEventListener('mousedown', (event) => event.preventDefault());
  node.addEventListener('click', (event) => {
    event.stopPropagation();
    onClick();
  });
  return node;
}

function button(className, text, label) {
  const node = element('button', className, text);
  node.title = label;
  node.setAttribute('aria-label', label);
  return node;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
