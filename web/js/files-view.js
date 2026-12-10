/** The changed-files pane: a commit's changes against one of its parents, or changes against a fixed base, as a tree, with the file selection. */

import { buildTree, findChange } from './file-tree.js';
import { shortHash } from './format.js';
import { WORDS, fill } from './words.js';

const ROW_PADDING = 8;
const INDENT = 16;
const STATUS_TITLES = { A: 'Added', M: 'Modified', D: 'Deleted', R: 'Renamed', C: 'Copied', T: 'Type changed' };

/** Creates the files pane; `onSelectFile` gets the selected change and what it is compared with, or nulls; `onSelectParent` a parent's index; right-clicks. */
export function createFilesView(root, { onSelectFile = () => {}, onSelectParent = () => {}, onContextMenu = () => {} } = {}) {
  root.replaceChildren();
  root.classList.add('files');
  const header = element('div', 'files-header');
  const summary = element('span', 'files-summary');
  const parentSelect = element('select', 'files-parent');
  header.append(summary, parentSelect);
  const list = element('div', 'files-list');
  list.tabIndex = 0;
  const message = element('div', 'pane-message');
  root.append(header, list, message);
  header.hidden = true;

  let words = WORDS.gitTerms;
  let commit = null;
  let parentIndex = 0;
  let base = null;
  let entries = [];
  let groups = new Map();
  let collapsed = new Set();
  let current = null;
  let selectedPath = null;

  const parent = () => base ?? commit.parents[parentIndex] ?? 'empty';
  const parentText = (hash, index) => fill(words.files.parent, { number: index + 1, version: shortHash(hash) });
  const visible = (entry) => entry.dirs.every((path) => !collapsed.has(path));

  function clearList() {
    list.replaceChildren();
    entries = [];
    groups = new Map();
    summary.textContent = '';
    header.hidden = parentSelect.hidden;
  }

  function showMessage(text, error = false) {
    clearList();
    message.className = error ? 'pane-message error' : 'pane-message';
    message.textContent = text;
    message.hidden = text === '';
    if (current === null) return;
    current = null;
    onSelectFile(null, null);
  }

  function setCollapsed(path, value) {
    if (value) collapsed.add(path);
    else collapsed.delete(path);
    const { group, chevron } = groups.get(path);
    group.hidden = value;
    chevron.textContent = value ? '▸' : '▾';
  }

  function choose(entry, scroll = true) {
    current?.row.classList.remove('selected');
    current = entry;
    selectedPath = entry.change.path;
    entry.row.classList.add('selected');
    if (scroll) entry.row.scrollIntoView({ block: 'nearest' });
    onSelectFile(entry.change, parent());
  }

  function entryAt(path) {
    const change = findChange(entries.map((entry) => entry.change), path);
    return entries.find((entry) => entry.change === change);
  }

  function reveal(entry) {
    for (const dir of entry.dirs) setCollapsed(dir, false);
    choose(entry);
  }

  function move(step) {
    let at = current === null ? (step > 0 ? -1 : entries.length) : current.index;
    for (at += step; at >= 0 && at < entries.length; at += step) {
      if (visible(entries[at])) return choose(entries[at]);
    }
  }

  function render(nodes, container, depth, dirs) {
    for (const node of nodes) {
      if (node.type === 'dir') {
        const row = element('div', 'tree-row tree-dir');
        const chevron = element('span', 'tree-chevron');
        row.append(chevron, element('span', 'tree-name', node.name), element('span', 'tree-count', String(node.fileCount)));
        row.style.paddingLeft = `${ROW_PADDING + depth * INDENT}px`;
        row.title = node.path;
        const group = element('div', 'tree-group');
        groups.set(node.path, { group, chevron });
        setCollapsed(node.path, collapsed.has(node.path));
        row.addEventListener('click', () => setCollapsed(node.path, !collapsed.has(node.path)));
        container.append(row, group);
        render(node.children, group, depth + 1, [...dirs, node.path]);
      } else {
        const entry = { change: node.change, row: fileRow(node, words), dirs, index: entries.length };
        entry.row.style.paddingLeft = `${ROW_PADDING + (depth + 1) * INDENT}px`;
        entry.row.addEventListener('click', (event) => {
          if (!event.ctrlKey) choose(entry);
        });
        entries.push(entry);
        container.append(entry.row);
      }
    }
  }

  // a file row's right-click or Control-click opens its menu, leaving the focus and the chosen file as they were
  list.addEventListener('mousedown', (event) => {
    if ((event.button === 2 || event.ctrlKey) && event.target.closest('.tree-file')) event.preventDefault();
  });
  list.addEventListener('contextmenu', (event) => {
    const row = event.target.closest('.tree-file');
    if (row === null) return;
    event.preventDefault();
    const { change } = entries.find((entry) => entry.row === row);
    onContextMenu({ change, x: event.clientX, y: event.clientY });
  });
  list.addEventListener('keydown', (event) => {
    if ((event.key !== 'ArrowUp' && event.key !== 'ArrowDown') || event.metaKey || event.altKey || event.ctrlKey) return;
    event.preventDefault();
    move(event.key === 'ArrowUp' ? -1 : 1);
  });
  parentSelect.setAttribute('aria-label', words.files.compare);
  parentSelect.addEventListener('change', () => {
    parentIndex = parentSelect.selectedIndex;
    showMessage('Loading changes…');
    onSelectParent(parentIndex);
  });

  return {
    /** Shows a commit's parent selector and a loading indicator until its changes arrive, or an empty pane for null. */
    setCommit(next) {
      if (next?.hash !== commit?.hash) collapsed = new Set();
      commit = next;
      base = null;
      parentIndex = 0;
      parentSelect.hidden = commit === null || commit.parents.length < 2;
      parentSelect.replaceChildren(...(commit?.parents ?? []).map((hash, index) => new Option(parentText(hash, index), hash)));
      showMessage(commit === null ? '' : 'Loading changes…');
    },
    /** Shows the commit's changes against a parent, selecting the preferred path, else the previous one, else the first; false when preferred isn't changed. */
    setChanges(changes, index, preferred = null) {
      parentIndex = index;
      parentSelect.selectedIndex = index;
      if (changes.length === 0) {
        showMessage('No changes');
        return preferred === null;
      }
      clearList();
      message.hidden = true;
      summary.textContent = changes.length === 1 ? '1 file' : `${changes.length.toLocaleString('en-US')} files`;
      header.hidden = false;
      render(buildTree(changes), list, 0, []);
      const wanted = preferred === null ? undefined : entryAt(preferred);
      if (wanted) reveal(wanted);
      else choose(entries.find((entry) => entry.change.path === selectedPath) ?? entries[0]);
      return preferred === null || wanted !== undefined;
    },
    /** Shows changes against `base` as `setChanges` does, without a parent selector; a later call with the same base keeps the scroll and folders. */
    setCompared(changes, nextBase, { emptyText, preferred = null }) {
      const staying = base === nextBase;
      if (!staying) collapsed = new Set();
      commit = null;
      base = nextBase;
      parentSelect.hidden = true;
      parentSelect.replaceChildren();
      if (changes.length === 0) {
        showMessage(emptyText);
        return preferred === null;
      }
      const { scrollTop } = list;
      const previous = selectedPath;
      clearList();
      message.hidden = true;
      summary.textContent = changes.length === 1 ? '1 file' : `${changes.length.toLocaleString('en-US')} files`;
      header.hidden = false;
      render(buildTree(changes), list, 0, []);
      list.scrollTop = staying ? scrollTop : 0;
      const wanted = preferred === null ? undefined : entryAt(preferred);
      if (wanted) {
        reveal(wanted);
      } else {
        const entry = entries.find((candidate) => candidate.change.path === selectedPath) ?? entries[0];
        choose(entry, !staying || entry.change.path !== previous);
      }
      return preferred === null || wanted !== undefined;
    },
    /** Shows an error's message in place of the changes. */
    showError(text) {
      showMessage(text, true);
    },
    /** Shows that a commit's contents aren't downloaded: `text`, as an error when `error`, and a Download button that is disabled while `busy`. */
    showDownload({ text, error = false, busy = false, onDownload }) {
      showMessage(text, error);
      const button = element('button', '', 'Download');
      button.disabled = busy;
      button.addEventListener('click', onDownload);
      message.classList.add('with-action');
      message.replaceChildren(element('div', '', text), button);
    },
    /** Redraws the pane's texts in the window's words, keeping the list, its folders and the selection. */
    setWords(next) {
      words = next;
      parentSelect.setAttribute('aria-label', words.files.compare);
      [...parentSelect.options].forEach((option, index) => {
        option.text = parentText(option.value, index);
      });
      for (const { row, change } of entries) rowTexts(row, change, words);
    },
    /** Selects a file by its new or old path, expanding its directories; returns false when the commit doesn't change it. */
    select(path) {
      const entry = entryAt(path);
      if (!entry) return false;
      reveal(entry);
      return true;
    },
  };
}

function fileRow({ name, change }, words) {
  const row = element('div', 'tree-row tree-file');
  const letter = change.conflicted ? 'U' : change.status;
  const status = element('span', `file-status status-${letter}`, letter);
  const label = element('span', 'tree-name');
  if (change.oldPath !== null) label.append(element('span', 'file-old', `${oldName(change)} → `));
  label.append(name);
  const counts = element('span', 'file-counts');
  if (change.untracked) {
    counts.append(element('span', 'file-untracked'));
  } else if (change.added === null) {
    counts.append(element('span', 'file-binary', 'binary'));
  } else {
    counts.append(element('span', change.added ? 'file-added' : 'file-zero', `+${change.added}`));
    counts.append(element('span', change.deleted ? 'file-deleted' : 'file-zero', `−${change.deleted}`));
  }
  row.append(status, label, counts);
  row.title = change.oldPath === null ? change.path : `${change.oldPath} → ${change.path}`;
  rowTexts(row, change, words);
  return row;
}

function rowTexts(row, change, words) {
  const status = row.querySelector('.file-status');
  if (change.conflicted) status.title = 'Conflicted';
  else if (change.untracked) status.title = fill(words.change.untrackedStatus, { status: STATUS_TITLES[change.status] });
  else status.title = STATUS_TITLES[change.status] + (change.similarity === null ? '' : `, ${change.similarity}% similar`);
  const untracked = row.querySelector('.file-untracked');
  if (untracked !== null) untracked.textContent = change.repository ? words.change.repository : words.change.untracked;
}

function oldName({ oldPath, path }) {
  const directory = (text) => text.slice(0, text.lastIndexOf('/') + 1);
  return directory(oldPath) === directory(path) ? oldPath.slice(directory(oldPath).length) : oldPath;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
