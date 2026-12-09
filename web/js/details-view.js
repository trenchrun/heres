/** The selected commit's details: its message, author and committer, hash, parents and refs; or a summary of the uncommitted changes or a range's. */

import { agentLine } from './agents.js';
import { formatDate, shortHash } from './format.js';
import { noteLabel } from './notes.js';
import { noteCard } from './notes-view.js';
import { commentLabel } from './review.js';
import { commentNode } from './review-view.js';
import { WORDS, fill } from './words.js';

const COPIED_MS = 1500;

/** Creates the details pane; `onSelectParent` gets a parent's hash, `onCopy` text to copy and returns a promise, the cards' callbacks their number or key. */
export function createDetailsView(
  root,
  { onSelectParent = () => {}, onCopy = async () => {}, onSelectNote = () => {}, onContextMenu = () => {}, commentActions = {} } = {},
) {
  root.replaceChildren();
  root.classList.add('details');
  let words = WORDS.gitTerms;
  let summary = null;
  let showing = false;
  let notes = { entries: [], kind: null, count: 0 };
  let notesBlock = null;
  let currentNote = null;
  let comments = { entries: [], kind: null, editor: null };
  let commentsBlock = null;
  let currentComment = null;
  let content = null;
  let cleared = false;

  // the content alone is replaced, so an editor among the cards keeps its focus
  function show(shown, shownSummary = null, isContent = true) {
    showing = isContent;
    summary = shownSummary;
    cleared = false;
    if (content?.parentNode === root) content.replaceWith(shown);
    else root.prepend(shown);
    content = shown;
  }

  function editing(entries, editor) {
    return editor !== null && entries.some(({ note }) => note.key === editor.key) ? editor : null;
  }

  function sameComments(entries, kind, editor) {
    const [before, after] = [editing(comments.entries, comments.editor), editing(entries, editor)];
    if (before?.key !== after?.key || before?.place !== after?.place) return false;
    if (entries.length !== comments.entries.length) return false;
    return entries.length === 0 || (kind === comments.kind && entries.every((entry, at) => entry.note === comments.entries[at].note));
  }

  // the details pane lists comments on files the shown changes don't, so their lines are nowhere to be found
  function commentItem(comment, kind) {
    const located = { state: 'unknown' };
    const label = commentLabel(comment, { placement: 'details', kind, located }, words);
    return commentNode(comment, { label, located, current: comment.key === currentComment, quoted: true, editor: comments.editor, actions: commentActions });
  }

  function drawNotes() {
    notesBlock?.remove();
    notesBlock = null;
    showCards();
    if (notes.entries.length === 0) return;
    notesBlock = element('div', 'details-notes');
    for (const { note } of notes.entries) {
      const label = noteLabel(note, { placement: 'details', kind: notes.kind }, words);
      notesBlock.append(noteCard(note, { label, count: notes.count, current: note.number === currentNote, onSelect: onSelectNote }));
    }
    if (commentsBlock === null) root.append(notesBlock);
    else commentsBlock.before(notesBlock);
  }

  function drawComments() {
    commentsBlock?.remove();
    commentsBlock = null;
    showCards();
    if (comments.entries.length === 0) return;
    commentsBlock = element('div', 'details-notes');
    commentsBlock.append(...comments.entries.map(({ note }) => commentItem(note, comments.kind)));
    root.append(commentsBlock);
  }

  function showCards() {
    root.classList.toggle('with-notes', notes.entries.length + comments.entries.length > 0);
  }

  function sameNotes(entries, kind, count) {
    if (entries.length !== notes.entries.length) return false;
    if (entries.length === 0) return true;
    return kind === notes.kind && count === notes.count && entries.every((entry, at) => entry.note === notes.entries[at].note);
  }

  function showMessage(text, error = false) {
    show(element('div', error ? 'pane-message error' : 'pane-message', text), null, false);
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
      button.title = button.disabled ? fill(words.details.notLoaded, { version: parent }) : parent;
      button.addEventListener('click', () => onSelectParent(parent));
      value.append(button);
    }
    return value;
  }

  // buttons, cards and the editor report nothing
  root.addEventListener('contextmenu', (event) => {
    if (!showing || event.target.closest('button, .note-card, .comment-card, .comment-editor') !== null) return;
    event.preventDefault();
    const selection = document.getSelection();
    const hasText = selection !== null && !selection.isCollapsed && root.contains(selection.anchorNode) && root.contains(selection.focusNode);
    onContextMenu({ x: event.clientX, y: event.clientY, hasText });
  });

  return {
    /** Shows that no commit is selected. */
    clear() {
      showMessage(words.details.select);
      cleared = true;
    },
    /** Shows a loading indicator in place of the details. */
    showLoading() {
      showMessage('Loading details…');
    },
    /** Shows an error's message in place of the details. */
    showError(text) {
      showMessage(text, true);
    },
    /** Shows a commit's details with its ref labels and agents; `isLoaded` tells which parents the log can select. */
    setCommit(commit, { labels = [], agents = [], isLoaded = () => false } = {}) {
      const texts = words.details;
      const content = element('div', 'details-content');
      const { subject, body } = splitMessage(commit.message);
      const message = element('div', 'details-message');
      message.append(element('div', subject === '' ? 'details-subject empty' : 'details-subject', subject || words.log.noMessage));
      if (body !== '') message.append(element('div', 'details-body', body));

      const meta = element('dl', 'details-meta');
      meta.append(element('dt', '', texts.author), person(commit.author, commit.authorEmail, commit.authorTime));
      const sameCommitter =
        commit.committer === commit.author && commit.committerEmail === commit.authorEmail && commit.committerTime === commit.authorTime;
      if (!sameCommitter) meta.append(element('dt', '', texts.committer), person(commit.committer, commit.committerEmail, commit.committerTime));
      if (agents.length > 0) meta.append(element('dt', '', agents.length > 1 ? 'Agents' : 'Agent'), agentsValue(agents));
      meta.append(element('dt', '', texts.hash), hashValue(commit.hash));
      meta.append(element('dt', '', commit.parents.length > 1 ? texts.parents : texts.parent), parentsValue(commit.parents, isLoaded));
      if (labels.length > 0) {
        const refs = element('dd', 'details-refs');
        for (const label of labels) {
          const ref = element('span', `ref ref-${label.kind}`, label.text);
          ref.classList.toggle('in-worktree', label.worktree);
          ref.title = label.title;
          refs.append(ref);
        }
        meta.append(element('dt', '', labels.length > 1 ? texts.refs : texts.ref), refs);
      }
      content.append(message, meta);
      show(content);
    },
    /** Shows the uncommitted changes' heading and the summary's two lines, leaving the pane as it is when it shows the same summary. */
    setUncommitted({ base, counts }) {
      showSummary(words.uncommitted.changes, base, counts);
    },
    /** Shows the range heading and `rangeSummary`'s two lines, leaving the pane as it is when it shows the same summary. */
    setRange({ ends, counts }) {
      showSummary('Range', ends, counts);
    },
    /** Draws a card for each `{ note, unchanged }` of a set of `count` below the pane's content, labelled for what `kind` shows; none for an empty list. */
    setNotes(entries, kind, count = 0) {
      if (sameNotes(entries, kind, count)) return;
      notes = { entries, kind, count };
      drawNotes();
    },
    /** Draws a card for each `{ note: comment }` below the note cards, labelled for what `kind` shows, or the editor in place of the one it edits. */
    setComments(entries, kind, editor) {
      const same = sameComments(entries, kind, editor);
      comments = { entries, kind, editor };
      if (same) return;
      drawComments();
    },
    /** Redraws the message without a commit and the cards' labels in the window's words; a commit or a summary takes them from its next call. */
    setWords(next) {
      words = next;
      if (cleared) this.clear();
      drawNotes();
      drawComments();
    },
    /** Highlights the card of comment `key`, or none for null. */
    setCurrentComment(key) {
      currentComment = key;
      for (const card of commentsBlock?.querySelectorAll('.comment-card') ?? []) card.classList.toggle('current', card.dataset.comment === String(key));
    },
    /** Scrolls the card or editor of comment `key` into view; returns false when the pane shows neither. */
    revealComment(key) {
      const node = [...(commentsBlock?.children ?? [])].find((candidate) => candidate.dataset.comment === String(key));
      node?.scrollIntoView({ block: 'nearest' });
      return node !== undefined;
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

function agentsValue(agents) {
  const value = element('dd', 'details-agents');
  for (const agent of agents) {
    const line = element('div', 'details-agent');
    line.append(element('span', 'agent-icon'), agentLine(agent));
    value.append(line);
  }
  return value;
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
