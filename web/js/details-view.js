/** The selected commit's details: its message, author and committer, hash, parents and refs; or a summary of the uncommitted changes or a range's. */

import { formatDate, shortHash } from './format.js';
import { noteLabel } from './notes.js';
import { noteCard } from './notes-view.js';

const COPIED_MS = 1500;

/** Creates the details pane; `onSelectParent` gets a clicked parent's hash, `onCopy` the text to copy and returns a promise, `onSelectNote` a card's number. */
export function createDetailsView(root, { onSelectParent = () => {}, onCopy = async () => {}, onSelectNote = () => {} } = {}) {
  root.replaceChildren();
  root.classList.add('details');
  let summary = null;
  let notes = { entries: [], kind: null, count: 0 };
  let notesBlock = null;
  let currentNote = null;

  function show(content, shownSummary = null) {
    summary = shownSummary;
    root.replaceChildren(content, ...(notesBlock === null ? [] : [notesBlock]));
  }

  function sameNotes(entries, kind, count) {
    if (entries.length !== notes.entries.length) return false;
    if (entries.length === 0) return true;
    return kind === notes.kind && count === notes.count && entries.every((entry, at) => entry.note === notes.entries[at].note);
  }

  function showMessage(text, error = false) {
    show(element('div', error ? 'pane-message error' : 'pane-message', text));
  }

  function showSummary(heading, first, second) {
    const key = [heading, first, second].join('\n');
    if (key === summary) return;
    const content = element('div', 'details-content');
    const message = element('div', 'details-message');
    message.append(element('div', 'details-subject', heading));
    const lines = element('div', 'details-summary');
    lines.append(element('div', '', first), element('div', '', second));
    content.append(message, lines);
    show(content, key);
  }

  function person(name, email, time) {
    const value = element('dd', '', `${name} <${email}>`);
    const date = element('span', 'details-date', formatDate(time, Date.now()));
    date.title = new Date(time * 1000).toLocaleString();
    value.append(date);
    return value;
  }

  function hashValue(hash) {
    const value = element('dd', 'details-hash-row');
    const button = element('button', 'details-copy', 'Copy');
    const status = element('span', 'details-copy-status');
    status.setAttribute('role', 'status');
    button.addEventListener('click', async () => {
      try {
        await onCopy(hash);
        status.className = 'details-copy-status';
        status.textContent = 'Copied';
        setTimeout(() => {
          if (status.textContent === 'Copied') status.textContent = '';
        }, COPIED_MS);
      } catch (error) {
        status.className = 'details-copy-status error';
        status.textContent = `Couldn't copy: ${error.message}`;
      }
    });
    value.append(element('span', 'details-hash', hash), button, status);
    return value;
  }

  function parentsValue(parents, isLoaded) {
    const value = element('dd', 'details-parents');
    if (parents.length === 0) value.append(element('span', 'details-none', 'None'));
    for (const parent of parents) {
      const button = element('button', 'details-parent', shortHash(parent));
      button.disabled = !isLoaded(parent);
      button.title = button.disabled ? `${parent} (not in the loaded commits)` : parent;
      button.addEventListener('click', () => onSelectParent(parent));
      value.append(button);
    }
    return value;
  }

  return {
    /** Shows that no commit is selected. */
    clear() {
      showMessage('Select a commit');
    },
    /** Shows a loading indicator in place of the details. */
    showLoading() {
      showMessage('Loading details…');
    },
    /** Shows an error's message in place of the details. */
    showError(text) {
      showMessage(text, true);
    },
    /** Shows a commit's details with its ref labels; `isLoaded` tells which parents the log can select. */
    setCommit(commit, { labels = [], isLoaded = () => false } = {}) {
      const content = element('div', 'details-content');
      const { subject, body } = splitMessage(commit.message);
      const message = element('div', 'details-message');
      message.append(element('div', subject === '' ? 'details-subject empty' : 'details-subject', subject || '(no message)'));
      if (body !== '') message.append(element('div', 'details-body', body));

      const meta = element('dl', 'details-meta');
      meta.append(element('dt', '', 'Author'), person(commit.author, commit.authorEmail, commit.authorTime));
      const sameCommitter =
        commit.committer === commit.author && commit.committerEmail === commit.authorEmail && commit.committerTime === commit.authorTime;
      if (!sameCommitter) meta.append(element('dt', '', 'Committer'), person(commit.committer, commit.committerEmail, commit.committerTime));
      meta.append(element('dt', '', 'Hash'), hashValue(commit.hash));
      meta.append(element('dt', '', commit.parents.length > 1 ? 'Parents' : 'Parent'), parentsValue(commit.parents, isLoaded));
      if (labels.length > 0) {
        const refs = element('dd', 'details-refs');
        for (const label of labels) {
          const ref = element('span', `ref ref-${label.kind}`, label.text);
          ref.title = label.title;
          refs.append(ref);
        }
        meta.append(element('dt', '', labels.length > 1 ? 'Refs' : 'Ref'), refs);
      }
      content.append(message, meta);
      show(content);
    },
    /** Shows the uncommitted changes' heading and the summary's two lines, leaving the pane as it is when it shows the same summary. */
    setUncommitted({ base, counts }) {
      showSummary('Uncommitted changes', base, counts);
    },
    /** Shows the range heading and `rangeSummary`'s two lines, leaving the pane as it is when it shows the same summary. */
    setRange({ ends, counts }) {
      showSummary('Range', ends, counts);
    },
    /** Draws a card for each `{ note, unchanged }` of a set of `count` below the pane's content, labelled for what `kind` shows; none for an empty list. */
    setNotes(entries, kind, count = 0) {
      if (sameNotes(entries, kind, count)) return;
      notes = { entries, kind, count };
      notesBlock?.remove();
      notesBlock = null;
      root.classList.toggle('with-notes', entries.length > 0);
      if (entries.length === 0) return;
      notesBlock = element('div', 'details-notes');
      for (const { note } of entries) {
        const label = noteLabel(note, { placement: 'details', kind });
        notesBlock.append(noteCard(note, { label, count, current: note.number === currentNote, onSelect: onSelectNote }));
      }
      root.append(notesBlock);
    },
    /** Highlights the card of note `number`, or none for null. */
    setCurrentNote(number) {
      currentNote = number;
      for (const card of notesBlock?.children ?? []) card.classList.toggle('current', Number(card.dataset.note) === number);
    },
    /** Scrolls the card of note `number` into view; returns false when the pane shows none. */
    revealNote(number) {
      const card = [...(notesBlock?.children ?? [])].find((candidate) => Number(candidate.dataset.note) === number);
      card?.scrollIntoView({ block: 'nearest' });
      return card !== undefined;
    },
  };
}

function splitMessage(message) {
  // the subject is the first paragraph, as git takes it
  const separator = /\n[ \t]*\n/.exec(message);
  if (!separator) return { subject: message, body: '' };
  return { subject: message.slice(0, separator.index), body: message.slice(separator.index + separator[0].length).replace(/^(?:[ \t]*\n)+/, '') };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
