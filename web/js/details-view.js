/** The selected commit's details: its message, author and committer, hash, parents and refs; a Heres version's who, when and why;
    or a summary of the uncommitted changes or a range's. */

import { agentLine } from './agents.js';
import { formatDate, shortHash } from './format.js';
import { versionDetails, versionSummary } from './kept-versions.js';
import { noteLabel } from './notes.js';
import { keptNoteCard, keptNotesFailure, keptSetHeading, noteCard } from './notes-view.js';
import { splitMessage } from './parse.js';
import { commentLabel } from './review.js';
import { commentNode } from './review-view.js';
import { cardDetails } from './timeline.js';
import { WORDS, fill } from './words.js';

const COPIED_MS = 1500;
const FULL_DATE = new Intl.DateTimeFormat(undefined, { dateStyle: 'full', timeStyle: 'short' });

/** Creates the details pane; `onSelectParent` gets a parent's hash, `onCopy` text to copy and returns a promise, the cards' callbacks their number or key. */
export function createDetailsView(
  root,
  {
    onSelectParent = () => {},
    onCopy = async () => {},
    onSelectNote = () => {},
    onContextMenu = () => {},
    commentActions = {},
    onGetBack = () => {},
    onSaveCopy = () => {},
    keptImages = { load: async () => '', open: () => {} },
  } = {},
) {
  root.replaceChildren();
  root.classList.add('details');
  let words = WORDS.gitTerms;
  let summary = null;
  let showing = false;
  let kept = { groups: [], kind: null, failure: null };
  let keptBlock = null;
  let notes = { entries: [], kind: null, count: 0 };
  let notesBlock = null;
  let currentNote = null;
  let comments = { entries: [], kind: null, editor: null };
  let commentsBlock = null;
  let currentComment = null;
  let content = null;
  let cleared = false;
  let layout = 'pane';
  let redraw = null;
  const changesLine = element('div', 'details-changes');
  let actions = { getBack: null, saveCopy: null };
  const actionsRow = element('div', 'details-actions');
  const actionButtons = { getBack: actionButton(onGetBack), saveCopy: actionButton(onSaveCopy) };
  actionsRow.append(actionButtons.getBack, actionButtons.saveCopy);

  // the content alone is replaced, so an editor among the cards keeps its focus
  function show(shown, shownSummary = null, isContent = true) {
    showing = isContent;
    summary = shownSummary;
    cleared = false;
    if (content?.parentNode === root) content.replaceWith(shown);
    else root.prepend(shown);
    content = shown;
    placeChangesLine();
    placeActions();
  }

  // a card's line goes under its description, or under its first block without one
  function placeChangesLine() {
    if (layout !== 'card' || !showing || changesLine.textContent === '') {
      changesLine.remove();
      return;
    }
    (content.querySelector(':scope > .details-body') ?? content.firstChild).after(changesLine);
  }

  // a card's buttons go under its details, before the notes and comments
  function placeActions() {
    if (layout !== 'card' || !showing || (actions.getBack === null && actions.saveCopy === null)) {
      actionsRow.remove();
      return;
    }
    if (content.nextSibling !== actionsRow) content.after(actionsRow);
  }

  function drawActions() {
    for (const [name, button] of Object.entries(actionButtons)) {
      const shown = actions[name];
      button.hidden = shown === null;
      button.textContent = words.versionActions[name];
      button.disabled = shown?.enabled === false;
      button.title = shown?.reason ?? '';
    }
    placeActions();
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
    const current = comment.key === currentComment;
    return commentNode(comment, { label, located, current, quoted: true, editor: comments.editor, actions: commentActions, words });
  }

  function drawVersionNotes() {
    keptBlock?.remove();
    keptBlock = null;
    showCards();
    if (kept.groups.length === 0 && kept.failure === null) return;
    keptBlock = element('div', 'details-notes details-kept');
    if (kept.failure !== null) keptBlock.append(keptNotesFailure(fill(words.versionNotes.loadFailed, { error: kept.failure })));
    for (const { set, notes: entries } of kept.groups) {
      if (set.kind === 'unreadable') {
        keptBlock.append(keptNotesFailure(fill(words.versionNotes.unreadable, { error: set.error })));
        continue;
      }
      const group = element('div', 'kept-set');
      group.append(keptSetHeading(set, words));
      for (const { note } of entries) {
        const label = noteLabel(note, { placement: 'details', kind: kept.kind }, words);
        group.append(keptNoteCard(note, { label, images: keptImages, words }));
      }
      keptBlock.append(group);
    }
    const next = notesBlock ?? commentsBlock;
    if (next === null) root.append(keptBlock);
    else next.before(keptBlock);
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
    const shown = notes.entries.length + comments.entries.length + kept.groups.length + (kept.failure === null ? 0 : 1);
    root.classList.toggle('with-notes', shown > 0);
  }

  function sameVersionNotes(groups, kind, failure) {
    if (failure !== kept.failure || groups.length !== kept.groups.length) return false;
    if (groups.length === 0) return true;
    return kind === kept.kind && groups.every(({ set, notes: entries }, at) => {
      const before = kept.groups[at];
      return set === before.set && entries.length === before.notes.length && entries.every((entry, index) => entry.note === before.notes[index].note);
    });
  }

  function sameNotes(entries, kind, count) {
    if (entries.length !== notes.entries.length) return false;
    if (entries.length === 0) return true;
    return kind === notes.kind && count === notes.count && entries.every((entry, at) => entry.note === notes.entries[at].note);
  }

  function showMessage(text, error = false) {
    redraw = () => showMessage(text, error);
    show(element('div', error ? 'pane-message error' : 'pane-message', text), null, false);
  }

  function showSummary(heading, first, second) {
    redraw = () => showSummary(heading, first, second);
    const key = [layout, heading, first, second].join('\n');
    if (key === summary) return;
    const content = element('div', 'details-content');
    if (layout === 'pane') {
      const message = element('div', 'details-message');
      message.append(element('div', 'details-subject', heading));
      content.append(message);
    }
    const lines = element('div', 'details-summary');
    lines.append(element('div', '', first), element('div', '', second));
    content.append(lines);
    show(content, key);
  }

  function paneCommit(commit, { labels, agents, isLoaded }) {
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
    return content;
  }

  function cardCommit(commit, { labels, agents, userEmail, main, status }) {
    const texts = words.card;
    const { who, identities, when, description, replies, names, tags } = cardDetails({ commit, agents, labels, userEmail, main }, words);
    const content = element('div', 'details-content');
    const meta = element('dl', 'details-meta');
    const made = element('dd', 'details-agents');
    made.append(element('div', '', who));
    for (const identity of identities) {
      const line = element('div', 'details-agent');
      line.append(element('span', 'agent-icon'), identity);
      made.append(line);
    }
    meta.append(element('dt', '', texts.who), made, element('dt', '', texts.when), element('dd', '', when));
    if (status !== null) meta.append(element('dt', '', texts.status), element('dd', '', status));
    content.append(meta);
    if (description !== '') content.append(element('div', 'details-body', description));
    if (replies.length > 0) {
      const block = element('div', 'details-replies');
      block.append(element('div', 'details-replies-heading', texts.replies));
      block.append(...replies.map((reply) => element('div', '', fill(texts.reply, reply))));
      content.append(block);
    }
    if (names.length + tags.length === 0) return content;
    const refs = element('dl', 'details-meta');
    for (const [list, kind, text] of [[names, 'local', texts.names], [tags, 'tag', texts.tags]]) {
      if (list.length === 0) continue;
      const value = element('dd', 'details-refs');
      value.append(...list.map((name) => element('span', `ref ref-${kind}`, name)));
      refs.append(element('dt', '', fill(text, { count: list.length })), value);
    }
    content.append(refs);
    return content;
  }

  // a version's card holds who, when and why, then the large files left out; never a description
  function cardVersion(version) {
    const { who, why, leftOut } = versionDetails(version, words, Date.now());
    const content = element('div', 'details-content');
    const meta = element('dl', 'details-meta');
    meta.append(element('dt', '', words.card.who), element('dd', '', who), element('dt', '', words.card.when));
    meta.append(element('dd', '', FULL_DATE.format(version.time * 1000)), element('dt', '', words.keptVersions.why), element('dd', '', why));
    content.append(meta);
    if (leftOut !== null) content.append(element('div', 'details-left-out', leftOut));
    return content;
  }

  function paneVersion(version, { compared, isLoaded }) {
    const { who, why, leftOut } = versionDetails(version, words, Date.now());
    const texts = words.details;
    const content = element('div', 'details-content');
    const message = element('div', 'details-message');
    message.append(element('div', 'details-subject', versionSummary(version, words)));
    const meta = element('dl', 'details-meta');
    const made = element('dd', '', who);
    const date = element('span', 'details-date', formatDate(version.time, Date.now()));
    date.title = new Date(version.time * 1000).toLocaleString();
    made.append(date);
    meta.append(element('dt', '', texts.author), made, element('dt', '', words.keptVersions.why), element('dd', '', why));
    if (leftOut !== null) meta.append(element('dt', '', ''), element('dd', 'details-left-out', leftOut));
    meta.append(element('dt', '', texts.hash), hashValue(version.hash));
    meta.append(element('dt', '', texts.parent), parentsValue(compared === null ? [] : [compared], isLoaded));
    content.append(message, meta);
    return content;
  }

  // a press takes no focus from the timeline
  function actionButton(onPress) {
    const button = element('button', 'details-action');
    button.type = 'button';
    button.addEventListener('mousedown', (event) => event.preventDefault());
    button.addEventListener('click', () => onPress());
    return button;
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
    /** Lays the details out for the commit pane or for a timeline card; a change redraws what shows. */
    setLayout(next) {
      if (next === layout) return;
      layout = next;
      root.classList.toggle('card-layout', layout === 'card');
      const wasCleared = cleared;
      redraw?.();
      cleared = wasCleared;
    },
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
    /** Shows a commit's details with its labels and agents; `isLoaded` tells which parents the log can select, the other fields serve a card. */
    setCommit(commit, { labels = [], agents = [], isLoaded = () => false, userEmail = null, main = null, status = null } = {}) {
      redraw = () => this.setCommit(commit, { labels, agents, isLoaded, userEmail, main, status });
      show(layout === 'card' ? cardCommit(commit, { labels, agents, userEmail, main, status }) : paneCommit(commit, { labels, agents, isLoaded }));
    },
    /** Shows a Heres version's details; `compared` is what it compares with, null for the empty tree, and `isLoaded` tells whether it's selectable. */
    setVersion(version, { compared, isLoaded = () => false }) {
      redraw = () => this.setVersion(version, { compared, isLoaded });
      show(layout === 'card' ? cardVersion(version) : paneVersion(version, { compared, isLoaded }));
    },
    /** Shows the uncommitted changes' heading, a card's without it, and the summary's two lines, leaving them as they are when they're the same. */
    setUncommitted({ base, counts }) {
      showSummary(words.uncommitted.changes, base, counts);
    },
    /** Shows the range heading, a card's without it, and `rangeSummary`'s two lines, leaving them as they are when they're the same. */
    setRange({ ends, counts }) {
      showSummary('Range', ends, counts);
    },
    /** Shows the card's Get back and Save a copy buttons as `cardActions` gives them; the commit pane shows none. */
    setActions(next) {
      if (JSON.stringify(next) === JSON.stringify(actions)) return;
      actions = next;
      drawActions();
    },
    /** Shows the changes' summary line in a card, or nothing for ''; the commit pane shows none. */
    setChangesSummary(text) {
      changesLine.textContent = text;
      placeChangesLine();
    },
    /** Draws `detailsGroups`' kept sets, labelled for what `kind` shows, before the notes, or the sets' load `failure` message; none for neither. */
    setVersionNotes(groups, kind, failure = null) {
      if (sameVersionNotes(groups, kind, failure)) return;
      kept = { groups, kind, failure };
      drawVersionNotes();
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
      drawActions();
      drawVersionNotes();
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

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
