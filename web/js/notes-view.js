/** The notes bar, which steps through an agent's note set, the note cards the diff and details panes place, and the kept notes' cards and image viewer. */

import { formatDate } from './format.js';
import { parseMarkdown } from './markdown.js';
import { pictureMark } from './pictures-view.js';
import { fill } from './words.js';

const DEFAULT_TITLE = 'Notes from your agent';

/** Creates the notes bar; `onStep` gets -1 or 1, `onShowCurrent` runs on a click on the position, `onClose` on the close button. */
export function createNotesBar(root, { onStep, onShowCurrent, onClose }) {
  const title = element('span', 'notes-title');
  const previous = button('notes-step', '‹', 'Previous note');
  const position = element('button', 'notes-position');
  position.title = 'Show this note again';
  const next = button('notes-step', '›', 'Next note');
  const close = button('notes-close', '×', 'Close the notes');
  previous.addEventListener('click', () => onStep(-1));
  next.addEventListener('click', () => onStep(1));
  position.addEventListener('click', onShowCurrent);
  close.addEventListener('click', onClose);
  // the buttons take no focus, so the log keeps it
  for (const control of [previous, position, next, close]) control.addEventListener('mousedown', (event) => event.preventDefault());
  const steps = element('div', 'notes-steps');
  steps.append(previous, position, next);
  root.classList.add('notes-bar');
  root.setAttribute('aria-label', 'Notes');
  root.replaceChildren(title, steps, close);
  root.hidden = true;

  return {
    /** Shows the bar with the set's title, or the default one for null, and note `current` of `count`. */
    show({ title: text, current, count }) {
      title.textContent = text ?? DEFAULT_TITLE;
      title.title = title.textContent;
      position.textContent = `${current} of ${count}`;
      previous.disabled = current <= 1;
      next.disabled = current >= count;
      root.hidden = false;
    },
    /** Hides the bar. */
    hide() {
      root.hidden = true;
    },
  };
}

/** Builds a note's card: its number of `count`, its label and its text drawn from `parseMarkdown`; `onSelect` gets the number on a click. */
export function noteCard(note, { label, count, current, onSelect }) {
  const card = element('div', current ? 'note-card current' : 'note-card');
  card.dataset.note = String(note.number);
  const header = element('div', 'note-header');
  header.append(element('span', 'note-number', `${note.number} of ${count}`), element('span', 'note-label', label));
  const text = element('div', 'note-text');
  text.append(...markdownNodes(note.text));
  card.append(header, text);
  card.addEventListener('click', () => onSelect(note.number));
  return card;
}

/** Builds a kept note's card: its label, its text and its image, which `images.load` fetches and a click opens with `images.open`. */
export function keptNoteCard(note, { label, images, words }) {
  const card = element('div', 'note-card kept-note');
  const header = element('div', 'note-header');
  header.append(element('span', 'note-label', label));
  const text = element('div', 'note-text');
  text.append(...markdownNodes(note.text));
  card.append(header, text);
  if (note.image !== null) showImage(card, text, note, images, words);
  return card;
}

/** Builds a kept set's heading: its title, else the default one, and when it was kept in the log's date format. */
export function keptSetHeading(set, words) {
  const heading = element('div', 'kept-set-heading');
  const title = set.title ?? words.versionNotes.heading;
  const time = element('span', 'kept-set-time', fill(words.versionNotes.kept, { time: formatDate(set.time, Date.now()) }));
  time.title = new Date(set.time * 1000).toLocaleString();
  heading.append(element('span', 'kept-set-title', title), time);
  heading.title = title;
  return heading;
}

/** Builds the line that stands for a kept set that couldn't be read, or for sets that couldn't be loaded. */
export function keptNotesFailure(text) {
  return element('div', 'kept-notes-failure', text);
}

/** A full-size image over the page, closed by Esc or a click. */
export function createImageViewer(root) {
  const dialog = element('dialog', 'image-viewer');
  const frame = element('div', 'image-viewer-frame');
  const image = element('img');
  frame.append(image);
  dialog.append(frame);
  root.append(dialog);
  let focused = null;
  dialog.addEventListener('click', () => dialog.close());
  // the page's shortcuts wait while it's open; Esc still cancels it
  dialog.addEventListener('keydown', (event) => event.stopPropagation());
  dialog.addEventListener('close', () => {
    image.removeAttribute('src');
    if (focused?.isConnected) focused.focus({ preventScroll: true });
    focused = null;
  });

  return {
    /** Shows the image at `url` with `alt` as its text, scaled down to fit the window, with `mark`, a markBox, drawn over it when given. */
    open(url, alt, mark = null) {
      if (dialog.open) dialog.close();
      focused = document.activeElement;
      image.src = url;
      image.alt = alt;
      frame.replaceChildren(image, ...(mark === null ? [] : [pictureMark(mark)]));
      dialog.showModal();
    },
    /** Closes the viewer, returning the focus to where it was. */
    close() {
      if (dialog.open) dialog.close();
    },
  };
}

/** Draws text in the Markdown subset notes use, as block nodes. */
export function markdownNodes(text) {
  return parseMarkdown(text).map(blockNode);
}

// the image takes a placeholder's place above the text once it loads; a failure shows its line under the text
function showImage(card, text, note, images, words) {
  const slot = element('div', 'kept-note-image loading');
  text.before(slot);
  images.load(note).then(
    (url) => {
      const image = element('img');
      image.src = url;
      image.alt = words.versionNotes.imageAlt;
      image.addEventListener('click', () => images.open(url, image.alt));
      slot.classList.remove('loading');
      slot.replaceChildren(image);
    },
    (error) => {
      slot.remove();
      card.append(element('div', 'kept-note-failure', fill(words.versionNotes.imageFailed, { error: error.message })));
    },
  );
}

function blockNode(block) {
  if (block.type === 'code') {
    const pre = element('pre');
    pre.append(element('code', '', block.text));
    return pre;
  }
  if (block.type === 'paragraph') return linesNode('p', block.lines);
  const list = element(block.ordered ? 'ol' : 'ul');
  if (block.ordered && block.start !== 1) list.start = block.start;
  list.append(...block.items.map((lines) => linesNode('li', lines)));
  return list;
}

function linesNode(tag, lines) {
  const node = element(tag);
  lines.forEach((runs, at) => {
    if (at > 0) node.append(element('br'));
    node.append(...runs.map(runNode));
  });
  return node;
}

function runNode({ text, code, strong, em }) {
  let node = document.createTextNode(text);
  for (const [flag, tag] of [
    [code, 'code'],
    [em, 'em'],
    [strong, 'strong'],
  ]) {
    if (!flag) continue;
    const wrapper = element(tag);
    wrapper.append(node);
    node = wrapper;
  }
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
