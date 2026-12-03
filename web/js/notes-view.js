/** The notes bar, which steps through an agent's note set, and the note cards the diff and details panes place. */

import { parseMarkdown } from './markdown.js';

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

/** Draws text in the Markdown subset notes use, as block nodes. */
export function markdownNodes(text) {
  return parseMarkdown(text).map(blockNode);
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
