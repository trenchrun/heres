/** The one scroll: every changed file of what's selected as a section under a sticky header, each hosting an embedded diff view once it loads. */

import { estimatedHeight, reloadPlan, sections as sectionsOf, toLoad, windowKeys } from './changes-scroll.js';
import { createDiffView, sectionHeader } from './diff-view.js';
import { findChange } from './file-tree.js';
import { WORDS, fill } from './words.js';

// a section header's height in pixels, which a section reserves with its body's estimated height until it loads
const HEADER_HEIGHT = 25;

/** Creates the one scroll in `root`, asking `loadSection(change)` for a section's content as it nears the visible area; most callbacks are the diff view's. */
export function createChangesScroll(
  root,
  {
    loadSection,
    sectionView = () => 'lines',
    chooser = () => null,
    onChooseView = () => {},
    onLayoutChange = () => {},
    onImageLayoutChange = () => {},
    onSelectNote = () => {},
    commentActions = {},
  },
) {
  root.replaceChildren();
  root.classList.add('changes-scroll');
  const scroller = element('div', 'changes-scroller');
  const list = element('div', 'changes-list');
  const moreButton = element('button', 'changes-more');
  const message = element('div', 'pane-message');
  scroller.append(list, moreButton);
  root.append(scroller, message);

  let words = WORDS.gitTerms;
  let layout = 'unified';
  let imageLayout = 'sideBySide';
  // the shown changes, the key of what they belong to, whether the sections past the cap show, and the sections in order
  let changes = [];
  let place = null;
  let showAll = false;
  let shown = [];
  // each section by key: its node, change, diff view once it loads, state, last reply, whether it reloads when next in the window, and its load
  const entries = new Map();
  let generation = 0;
  // the message in place of the sections, a words key or a literal text, or null while the sections show
  let messageState = { key: 'select' };
  let cards = { byFile: new Map(), count: 0, editor: null };
  let currentNote = null;
  let currentComment = null;
  // the section at the top of the visible area and its offset from it, kept in place when sections above change height
  let anchor = null;
  let checking = false;

  const ordered = () => shown.map(({ key }) => entries.get(key));
  const viewport = () => ({ top: scroller.scrollTop, height: scroller.clientHeight });
  const boxes = () => ordered().map(({ key, node }) => ({ key, top: node.offsetTop, bottom: node.offsetTop + node.offsetHeight }));
  const cardsOf = (path) => {
    const { notes = [], comments = [] } = cards.byFile.get(path) ?? {};
    return { notes, count: cards.count, comments, editor: cards.editor };
  };
  const views = () => [...entries.values()].filter((entry) => entry.view !== null).map((entry) => entry.view);

  const resizes = new ResizeObserver(() => {
    if (anchor?.node.isConnected) {
      const wanted = anchor.node.offsetTop - anchor.offset;
      if (Math.abs(scroller.scrollTop - wanted) >= 1) scroller.scrollTop = wanted;
    }
    schedule();
  });
  resizes.observe(scroller);

  function updateAnchor() {
    const top = scroller.scrollTop;
    const entry = ordered().find(({ node }) => node.offsetTop + node.offsetHeight > top);
    anchor = entry === undefined ? null : { node: entry.node, offset: entry.node.offsetTop - top };
  }

  // keeps the section at the top of the visible area in place while `change` adds, removes or moves sections
  function anchored(change) {
    updateAnchor();
    const kept = anchor;
    change();
    if (kept?.node.isConnected) scroller.scrollTop = kept.node.offsetTop - kept.offset;
    updateAnchor();
  }

  function schedule() {
    if (checking) return;
    checking = true;
    requestAnimationFrame(() => {
      checking = false;
      check();
    });
  }

  function check() {
    if (shown.length === 0 || scroller.hidden) return;
    const loaded = new Set([...entries.values()].filter((entry) => entry.state === 'loaded' && !entry.stale).map(({ key }) => key));
    const loading = new Set([...entries.values()].filter((entry) => entry.state === 'loading').map(({ key }) => key));
    for (const key of toLoad(boxes(), viewport(), { loaded, loading })) start(entries.get(key));
  }

  function createEntry({ key, change }) {
    const node = element('div', 'changes-section');
    node.append(sectionHeader(change, words));
    const screen = scroller.clientHeight || window.innerHeight;
    node.style.minHeight = `${HEADER_HEIGHT + estimatedHeight(change, sectionView(change), screen)}px`;
    resizes.observe(node);
    return { key, change, node, view: null, state: 'idle', reply: null, stale: false, load: 0 };
  }

  function removeEntry(entry) {
    entry.view?.dispose();
    resizes.unobserve(entry.node);
    entry.node.remove();
    entries.delete(entry.key);
  }

  function createView(entry) {
    const viewRoot = element('div');
    const view = createDiffView(viewRoot, {
      embedded: true,
      onLayoutChange: (value) => {
        layout = value;
        for (const other of views()) if (other !== view) other.setLayout(value);
        onLayoutChange(value);
      },
      onImageLayoutChange: (value) => {
        imageLayout = value;
        for (const other of views()) if (other !== view) other.setImageLayout(value);
        onImageLayoutChange(value);
      },
      onChooseView,
      onSelectNote,
      commentActions,
    });
    view.setWords(words);
    view.setLayout(layout);
    view.setImageLayout(imageLayout);
    view.setCommenting(false);
    view.setCurrentNote(currentNote);
    view.setCurrentComment(currentComment);
    view.showLoading(entry.change);
    entry.node.replaceChildren(viewRoot);
    entry.view = view;
  }

  // a reload keeps the section's content until its reply, which redraws it only when its key changed
  async function start(entry) {
    if (entry.view === null) createView(entry);
    const load = ++entry.load;
    const current = generation;
    entry.state = 'loading';
    entry.stale = false;
    const stillWanted = () => current === generation && load === entry.load && entries.get(entry.key) === entry;
    try {
      const reply = await loadSection(entry.change);
      if (!stillWanted()) return;
      const previous = entry.reply;
      Object.assign(entry, { state: 'loaded', reply, change: reply.change });
      if (previous === null) entry.view.show(reply.change, reply.file, reply.result, null, cardsOf(reply.change.path), reply.view);
      else if (previous.key !== reply.key) entry.view.update(reply.change, reply.file, reply.result, cardsOf(reply.change.path), reply.view);
      entry.view.setChooser(chooser(reply.change, reply.result));
    } catch (error) {
      if (!stillWanted()) return;
      Object.assign(entry, { state: 'loaded', reply: null });
      entry.view.showError(entry.change, error.message);
    }
    entry.node.style.minHeight = '';
    schedule();
  }

  // shows `next` in order, keeping the entries of the keys it still holds with their content
  function placeSections(next) {
    const keys = new Set(next.map(({ key }) => key));
    for (const entry of [...entries.values()]) if (!keys.has(entry.key)) removeEntry(entry);
    let at = list.firstChild;
    for (const section of next) {
      if (!entries.has(section.key)) entries.set(section.key, createEntry(section));
      const { node } = entries.get(section.key);
      if (node === at) at = at.nextSibling;
      else list.insertBefore(node, at);
    }
    shown = next;
  }

  function showMore(more) {
    moreButton.hidden = more === 0;
    moreButton.textContent = more === 0 ? '' : fill(words.scroll.more, { count: more });
  }

  // drops every section, and the replies of their loads in flight
  function reset() {
    generation++;
    for (const entry of [...entries.values()]) removeEntry(entry);
    shown = [];
    anchor = null;
  }

  function showMessage(state) {
    reset();
    changes = [];
    messageState = state;
    scroller.hidden = true;
    message.hidden = false;
    message.className = state.error ? 'pane-message error' : 'pane-message';
    const text = state.key === undefined ? state.text : words.scroll[state.key];
    if (state.onDownload === undefined) {
      message.textContent = text;
      return;
    }
    const button = element('button', '', 'Download');
    button.disabled = state.busy;
    button.addEventListener('click', state.onDownload);
    message.classList.add('with-action');
    message.replaceChildren(element('div', '', text), button);
  }

  function showSections(next, more) {
    messageState = null;
    message.hidden = true;
    scroller.hidden = false;
    placeSections(next);
    showMore(more);
    schedule();
  }

  moreButton.addEventListener('click', () => {
    showAll = true;
    const { sections: next, more } = sectionsOf(changes, { showAll });
    anchored(() => showSections(next, more));
  });
  scroller.addEventListener('scroll', () => {
    updateAnchor();
    schedule();
  });
  showMessage({ key: 'select' });

  return {
    /** Shows that nothing is selected. */
    clear() {
      place = null;
      showMessage({ key: 'select' });
    },
    /** Shows the changes' loading indicator, unless the sections of `placeKey` show already. */
    showLoading(placeKey) {
      if (placeKey === place && messageState === null) return;
      place = null;
      showMessage({ key: 'loading' });
    },
    /** Shows an error's message in place of the sections. */
    showError(text) {
      place = null;
      showMessage({ text, error: true });
    },
    /** Shows that the changes aren't downloaded: `text`, as an error when `error`, and a Download button that is disabled while `busy`. */
    showDownload({ text, error = false, busy = false, onDownload }) {
      place = null;
      showMessage({ text, error, busy, onDownload });
    },
    /** Shows a section per change of `placeKey` from the top; the same place again keeps its sections and scroll, and reloads them when `live`. */
    show(next, placeKey, { live = false, emptyText = words.scroll.none } = {}) {
      const same = placeKey === place && messageState === null;
      place = placeKey;
      if (next.length === 0) {
        showMessage({ text: emptyText });
        return;
      }
      if (!same) {
        reset();
        showAll = false;
      }
      changes = next;
      const { sections: after, more } = sectionsOf(next, { showAll });
      if (!same) {
        showSections(after, more);
        scroller.scrollTop = 0;
        updateAnchor();
        return;
      }
      if (!live) return;
      const loaded = new Set([...entries.values()].filter((entry) => entry.state !== 'idle').map(({ key }) => key));
      const plan = reloadPlan({ sections: shown, loaded }, after, windowKeys(boxes(), viewport()));
      const changed = new Map(after.map(({ key, change }) => [key, change]));
      for (const key of [...plan.reload, ...plan.stale]) {
        const entry = entries.get(key);
        entry.change = changed.get(key);
        // a load in flight may read the files as they were, so its reply is dropped
        if (entry.state === 'loading') entry.load++;
        Object.assign(entry, { state: entry.reply === null ? 'idle' : 'loaded', stale: true });
      }
      anchored(() => showSections(after, more));
    },
    /** Reloads the loaded sections whose last reply `test` accepts, and those that failed or are loading, as each is next in the window. */
    reload(test) {
      for (const entry of entries.values()) {
        if (entry.state === 'idle' || (entry.state === 'loaded' && entry.reply !== null && !test(entry.reply))) continue;
        if (entry.state === 'loading') entry.load++;
        Object.assign(entry, { state: entry.reply === null ? 'idle' : 'loaded', stale: true });
      }
      schedule();
    },
    /** Gives each loaded section its file's notes and comments from `byFile`, a map of paths to `{ notes, comments }`, of a set of `count`. */
    setCards(byFile, count, editor) {
      cards = { byFile, count, editor };
      for (const entry of entries.values()) {
        if (entry.reply === null) continue;
        const { notes, comments } = cardsOf(entry.reply.change.path);
        entry.view.setNotes(notes, count);
        entry.view.setComments(comments, editor);
      }
    },
    /** Scrolls a file's section, by its new or old path, to the top, showing every section first when it's past the cap; false when not listed. */
    revealFile(path) {
      const change = findChange(changes, path);
      if (change === null || messageState !== null) return false;
      const key = JSON.stringify([change.path, change.oldPath]);
      if (!entries.has(key)) {
        showAll = true;
        const { sections: next, more } = sectionsOf(changes, { showAll });
        showSections(next, more);
      }
      scroller.scrollTop = entries.get(key).node.offsetTop;
      updateAnchor();
      schedule();
      return true;
    },
    /** Refreshes the loaded sections' choosers, enabled again after a choice. */
    refreshChoosers() {
      for (const entry of entries.values()) if (entry.reply !== null) entry.view.setChooser(chooser(entry.reply.change, entry.reply.result));
    },
    /** Highlights the card of note `number`, or none for null, in every section. */
    setCurrentNote(number) {
      currentNote = number;
      for (const view of views()) view.setCurrentNote(number);
    },
    /** Highlights the card of comment `key`, or none for null, in every section. */
    setCurrentComment(key) {
      currentComment = key;
      for (const view of views()) view.setCurrentComment(key);
    },
    /** Shows line diffs in a layout, `unified` or `split`, without reporting it to `onLayoutChange`. */
    setLayout(value) {
      layout = value;
      for (const view of views()) view.setLayout(value);
    },
    /** Switches every line diff to the other layout and reports it to `onLayoutChange`. */
    toggleLayout() {
      layout = layout === 'unified' ? 'split' : 'unified';
      anchored(() => {
        for (const view of views()) view.setLayout(layout);
      });
      onLayoutChange(layout);
    },
    /** Shows changed images in a layout, `sideBySide` or `blend`, without reporting it to `onImageLayoutChange`. */
    setImageLayout(value) {
      imageLayout = value;
      for (const view of views()) view.setImageLayout(value);
    },
    /** Redraws the scroll's texts in the window's words, keeping its sections and their content. */
    setWords(next) {
      words = next;
      for (const entry of entries.values()) {
        if (entry.view === null) entry.node.firstChild.replaceWith(sectionHeader(entry.change, words));
        else entry.view.setWords(words);
        if (entry.reply !== null) entry.view.setChooser(chooser(entry.reply.change, entry.reply.result));
      }
      if (messageState === null) showMore(sectionsOf(changes, { showAll }).more);
      else if (messageState.key !== undefined) message.textContent = words.scroll[messageState.key];
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
