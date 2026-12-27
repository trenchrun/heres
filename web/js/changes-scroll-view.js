/** The one scroll: every changed file of what's selected as a section under a sticky header, each hosting an embedded diff view once it loads. */

import { estimatedHeight, reloadPlan, sectionKey, sections as sectionsOf, toLoad, windowKeys } from './changes-scroll.js';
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
    quickLookOffer = () => false,
    onQuickLook = async () => {},
    previewOffer = () => false,
    onPreview = () => {},
    fileActionsOffer = () => false,
    onFileActions = () => {},
    onLayoutChange = () => {},
    onImageLayoutChange = () => {},
    onSelectNote = () => {},
    onActivate = () => {},
    onSelectLines = () => {},
    onAddComment = () => {},
    onPickComment = () => {},
    onCommentUnit = () => {},
    onChangeAction = () => {},
    onContextMenu = () => {},
    commentActions = {},
    keptImages,
  },
) {
  root.replaceChildren();
  root.classList.add('changes-scroll');
  const scroller = element('div', 'changes-scroller');
  const summary = element('div', 'changes-summary');
  const website = element('div', 'changes-website');
  const websiteText = element('span', 'changes-website-text');
  const websiteButton = element('button');
  const list = element('div', 'changes-list');
  const moreButton = element('button', 'changes-more');
  const message = element('div', 'pane-message');
  summary.hidden = true;
  website.hidden = true;
  website.append(websiteText, websiteButton);
  websiteButton.addEventListener('click', () => websiteLine?.onPreview());
  scroller.append(summary, website, list, moreButton);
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
  let websiteLine = null;
  let cards = { byFile: new Map(), count: 0, editor: null };
  let currentNote = null;
  let currentComment = null;
  let commenting = false;
  let fileActions = false;
  // the section at the top of the visible area and its offset from it, kept in place when sections above change height
  let anchor = null;
  let checking = false;

  const ordered = () => shown.map(({ key }) => entries.get(key));
  const viewport = () => ({ top: scroller.scrollTop, height: scroller.clientHeight });
  const boxes = () => ordered().map(({ key, node }) => ({ key, top: node.offsetTop, bottom: node.offsetTop + node.offsetHeight }));
  const cardsOf = (path) => {
    const { notes = [], comments = [], older = [] } = cards.byFile.get(path) ?? {};
    return { notes, count: cards.count, comments, older, editor: cards.editor };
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

  // a section without its diff view yet reports clicks and right-clicks itself
  function createEntry({ key, change }) {
    const node = element('div', 'changes-section');
    node.append(sectionHeader(change, words));
    const screen = scroller.clientHeight || window.innerHeight;
    node.style.minHeight = `${HEADER_HEIGHT + estimatedHeight(change, sectionView(change), screen)}px`;
    resizes.observe(node);
    const entry = { key, change, node, view: null, state: 'idle', reply: null, stale: false, load: 0, pending: null };
    node.addEventListener('mousedown', () => {
      if (entry.view === null) onActivate(key);
    });
    node.addEventListener('contextmenu', (event) => {
      if (entry.view !== null) return;
      event.preventDefault();
      onContextMenu(key, { x: event.clientX, y: event.clientY, hasText: false, header: node.firstChild.contains(event.target) });
    });
    return entry;
  }

  // keeps the sections in view in place, as the summary does
  function changeTop(change) {
    if (scroller.scrollTop > 0) {
      anchored(change);
      return;
    }
    change();
    updateAnchor();
  }

  function showWebsite() {
    website.hidden = websiteLine === null;
    websiteText.textContent = websiteLine?.text ?? '';
    websiteButton.textContent = words.site.preview;
    websiteButton.title = words.site.lineTitle;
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
      previewOffer,
      onPreview,
      onQuickLook,
      fileActionsOffer,
      onFileActions: (point) => onFileActions(entry.key, point),
      onActivate: () => onActivate(entry.key),
      onSelectLines: (positions) => onSelectLines(entry.key, positions),
      onSelectNote,
      onAddComment: () => onAddComment(entry.key),
      onPickComment,
      onCommentUnit: (unit, shown) => onCommentUnit(entry.key, unit, shown),
      onChangeAction: (action, shown) => onChangeAction(entry.key, action, shown),
      onContextMenu: (menu) => onContextMenu(entry.key, menu),
      commentActions,
      keptImages,
    });
    view.setWords(words);
    view.setLayout(layout);
    view.setImageLayout(imageLayout);
    view.setCommenting(commenting);
    view.setFileActions(fileActions);
    view.setCurrentNote(currentNote);
    view.setCurrentComment(currentComment);
    view.showLoading(entry.change);
    entry.node.replaceChildren(viewRoot);
    entry.view = view;
  }

  // a loaded section's chooser and Quick Look button, as the tools and words are
  function showTools({ view, reply }) {
    view.setChooser(chooser(reply.change, reply.result));
    view.setQuickLook(quickLookOffer(reply.change, reply.result));
  }

  function start(entry) {
    entry.pending = load(entry);
    return entry.pending;
  }

  // a reload keeps the section's content until its reply, which redraws it only when its key changed
  async function load(entry) {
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
      showTools(entry);
    } catch (error) {
      if (!stillWanted()) return;
      Object.assign(entry, { state: 'loaded', reply: null });
      entry.view.showError(entry.change, error.message);
    }
    entry.node.style.minHeight = '';
    schedule();
  }

  // waits for a section's current content, loading it first; false when it failed, or left before it loaded
  async function loaded(entry) {
    const current = generation;
    while (current === generation && entries.get(entry.key) === entry) {
      if (entry.state === 'loaded' && !entry.stale) return entry.reply !== null;
      await (entry.state === 'loading' ? entry.pending : start(entry));
    }
    return false;
  }

  // the section of a file by its new or old path, showing every section first when it's past the cap; null when not listed
  function entryOf(path) {
    const change = findChange(changes, path);
    if (change === null || messageState !== null) return null;
    const key = sectionKey(change);
    if (!entries.has(key)) {
      showAll = true;
      const { sections: next, more } = sectionsOf(changes, { showAll });
      anchored(() => showSections(next, more));
    }
    return entries.get(key);
  }

  // runs `act` on the diff view of a file's section once its content shows, keeping the section then at the top in place; false when none shows
  async function inSection(path, act) {
    const entry = entryOf(path);
    if (entry === null || !(await loaded(entry))) return false;
    const done = act(entry.view, entry.reply);
    updateAnchor();
    return done;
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
      // a section not loaded yet loads its file's latest change too
      for (const entry of entries.values()) if (changed.has(entry.key)) entry.change = changed.get(entry.key);
      for (const key of [...plan.reload, ...plan.stale]) {
        const entry = entries.get(key);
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
    /** Gives each loaded section its file's notes and comments from `byFile`, a map of paths to `{ notes, comments, older }`, of a set of `count`. */
    setCards(byFile, count, editor) {
      cards = { byFile, count, editor };
      for (const entry of entries.values()) {
        if (entry.reply === null) continue;
        const { notes, comments, older } = cardsOf(entry.reply.change.path);
        entry.view.setNotes(notes, count);
        entry.view.setComments(comments, editor, older);
      }
    },
    /** Scrolls a file's section, by its new or old path, to the top, showing every section first when it's past the cap; false when not listed. */
    revealFile(path) {
      const entry = entryOf(path);
      if (entry === null) return false;
      scroller.scrollTop = entry.node.offsetTop;
      updateAnchor();
      schedule();
      return true;
    },
    /** Selects the rows, or highlights the blocks, of the target `toTarget(reply)` gives in the section of `file`, loading it first; false when none shows. */
    selectLines(file, toTarget) {
      return inSection(file, (view, reply) => {
        view.select(toTarget(reply));
        return true;
      });
    },
    /** Scrolls note `number`'s card into view in the section of `file`, loading it first; resolves false when no section shows it. */
    revealNote(number, file) {
      return inSection(file, (view) => view.revealNote(number));
    },
    /** Scrolls comment `key`'s card, or the editor of a new comment for null, into view in the section of `file`, loading it first, as `revealNote`. */
    revealComment(key, file) {
      return inSection(file, (view) => view.revealComment(key));
    },
    /** The listed change of `path`, by its new or old path, or null when the scroll shows no sections. */
    changeOf(path) {
      return messageState === null ? findChange(changes, path) : null;
    },
    /** The loaded content of section `key`, `loadSection`'s reply, or null while it isn't loaded or after it failed. */
    shown(key) {
      const entry = entries.get(key);
      return entry === undefined || entry.state !== 'loaded' ? null : entry.reply;
    },
    /** Section `key`'s selected rows and column, as the diff view's `selectedRows`; none while it isn't loaded. */
    selectedRows(key) {
      return entries.get(key)?.view?.selectedRows() ?? { positions: [], column: null };
    },
    /** Section `key`'s file view's mark, as the diff view's `selectedMark`; null while it isn't loaded. */
    selectedMark(key) {
      return entries.get(key)?.view?.selectedMark() ?? null;
    },
    /** Clears section `key`'s cell selection, as the diff view's `clearMark`. */
    clearMark(key) {
      entries.get(key)?.view?.clearMark();
    },
    /** Reports each section's selection change to `onSelectLines` now instead of after the selection delay. */
    flushSelection() {
      for (const view of views()) view.flushSelection();
    },
    /** Shows the changes' summary line above the first section, or none for ''. */
    setSummary(text) {
      if (text === summary.textContent) return;
      // at the top the line shows; further down the sections in view stay in place
      changeTop(() => {
        summary.textContent = text;
        summary.hidden = text === '';
      });
    },
    /** Shows the Website line under the summary, with Preview, or none for null. */
    setWebsite(line) {
      const shown = websiteLine;
      websiteLine = line;
      if (line?.text === shown?.text) {
        showWebsite();
        return;
      }
      changeTop(showWebsite);
    },
    /** Shows the Comment button in the loaded sections' headers while `on`. */
    setCommenting(on) {
      commenting = on;
      for (const view of views()) view.setCommenting(on);
    },
    /** Shows the ⋯ button in the loaded sections' headers, of changes that offer file actions, while `on`. */
    setFileActions(on) {
      fileActions = on;
      for (const view of views()) view.setFileActions(on);
    },
    /** Refreshes the loaded sections' choosers, enabled again after a choice, and Quick Look buttons. */
    refreshChoosers() {
      for (const entry of entries.values()) if (entry.reply !== null) showTools(entry);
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
        if (entry.reply !== null) showTools(entry);
      }
      if (messageState === null) showMore(sectionsOf(changes, { showAll }).more);
      else if (messageState.key !== undefined) message.textContent = words.scroll[messageState.key];
      showWebsite();
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
