/** The diff pane: the selected file's header with its view chooser and the layout toggle, and its diff rows, its file view or the state in their place. */

import { splitRows, unifiedRows } from './diff-model.js';
import { fileKind, viewTool } from './file-kinds.js';
import { formatSize, shortHash } from './format.js';
import { createImageView } from './image-view.js';
import { createNotebookView } from './notebook-view.js';
import { noteLabel, placeNotes } from './notes.js';
import { keptNoteCard, noteCard } from './notes-view.js';
import { createPdfView } from './pdf-view.js';
import { itemShowingRow, placeProseComments } from './prose-comments.js';
import { emptyState, itemOfRow } from './prose-diff.js';
import { createProseView } from './prose-view.js';
import { commentLabel, holdsText, placeComments } from './review.js';
import { commentNode } from './review-view.js';
import { entryOfRow } from './settings-diff.js';
import { createSettingsFileView } from './settings-file-view.js';
import { createSlidesView } from './slides-view.js';
import { gridItems } from './table-diff.js';
import { placeTableComments } from './table-comments.js';
import { createTableView } from './table-view.js';
import { TOOL_NAMES } from './tools.js';
import { placeUnitComments } from './unit-comments.js';
import { WORDS, fill } from './words.js';

const LAYOUTS = [
  ['unified', 'Unified'],
  ['split', 'Side by side'],
];
const STATUS_TITLES = { A: 'Added', M: 'Modified', D: 'Deleted', R: 'Renamed', C: 'Copied', T: 'Type changed' };
const KIND_CLASSES = { ' ': 'diff-context', '-': 'diff-del', '+': 'diff-add' };
const MODE_NAMES = { 100644: 'regular file', 100755: 'executable', 120000: 'symbolic link', 160000: 'submodule' };
const MIN_DIGITS = 2;
const SELECTION_DELAY = 200;
// the bodies' scrolled parts, whose positions a redraw keeps
const SCROLLERS = [
  '.diff-scroll, .diff-side, .diff-stack, .prose-scroll, .image-scroll, .table-scroll, .settings-file-scroll, .notebook-scroll, .word-scroll, .slides-scroll',
  '.pdf-scroll',
].join(', ');
// the file views whose items take cards under them and a target's highlight
const ITEM_VIEWS = new Set(['prose', 'table', 'settings', 'notebook']);

/** Creates the diff pane, or an `embedded` file section; callbacks get toggled layouts, a chosen view, clicks, selected lines, notes, comments and menus. */
export function createDiffView(
  root,
  {
    embedded = false,
    onLayoutChange = () => {},
    onImageLayoutChange = () => {},
    onChooseView = () => {},
    previewOffer = () => false,
    onPreview = () => {},
    onQuickLook = async () => {},
    fileActionsOffer = () => false,
    onFileActions = () => {},
    onActivate = () => {},
    onSelectLines = () => {},
    onSelectNote = () => {},
    onAddComment = () => {},
    onPickComment = () => {},
    onCommentUnit = () => {},
    onChangeAction = () => {},
    onContextMenu = () => {},
    commentActions = {},
    keptImages = { load: async () => '', open: () => {} },
  } = {},
) {
  root.replaceChildren();
  root.classList.add('diff');
  root.classList.toggle('embedded', embedded);
  const header = element('div', 'diff-header');
  const title = element('div', 'diff-title');
  const toggle = element('div', 'diff-layout');
  toggle.setAttribute('role', 'group');
  const buttons = new Map(
    LAYOUTS.map(([value, label]) => {
      const button = element('button', '', label);
      button.addEventListener('click', () => {
        if (value !== layout) toggleLayout();
      });
      toggle.append(button);
      return [value, button];
    }),
  );
  const commentButton = element('button', 'diff-comment', 'Comment');
  commentButton.title = 'Comment on the selected lines, or on the file';
  // takes no focus, so the selected lines stay selected
  commentButton.addEventListener('mousedown', (event) => event.preventDefault());
  commentButton.addEventListener('click', () => onAddComment());
  const chooser = element('div', 'diff-chooser');
  chooser.setAttribute('role', 'group');
  chooser.hidden = true;
  const previewButton = element('button', 'diff-preview');
  previewButton.hidden = true;
  previewButton.addEventListener('click', () => onPreview(headed));
  const quickLookButton = element('button', 'diff-quick-look');
  quickLookButton.hidden = true;
  quickLookButton.addEventListener('click', async () => {
    const change = headed;
    opening = change;
    showQuickLookButton();
    await onQuickLook(change);
    // a press on another file since then waits for its own reply
    if (opening !== change) return;
    opening = null;
    showQuickLookButton();
  });
  const actionsButton = element('button', 'diff-actions', '⋯');
  actionsButton.hidden = true;
  actionsButton.addEventListener('mousedown', (event) => event.preventDefault());
  actionsButton.addEventListener('click', () => {
    const { left, bottom } = actionsButton.getBoundingClientRect();
    onFileActions({ x: left, y: bottom });
  });
  header.append(title, chooser, quickLookButton, previewButton, commentButton, toggle, actionsButton);
  const body = element('div', 'diff-body');
  root.append(header, body);
  const proseCallbacks = {
    onToggleFold: (rows) => {
      for (const row of rows) openRows.add(row);
      redraw();
    },
    onPickComment: (key) => onPickComment(key),
    onChangeAction: (action) => onChangeAction(action, current),
  };
  const proseRoot = element('div', 'prose-scroll');
  const prose = createProseView(proseRoot, proseCallbacks);
  const imageRoot = element('div', 'image-scroll');
  // a layout chosen in the image view or a notebook's comparison applies to both, then reaches the window
  const changeImageLayout = (value) => {
    setImageLayout(value);
    onImageLayoutChange(value);
  };
  const images = createImageView(imageRoot, { onLayoutChange: changeImageLayout });
  const tableRoot = element('div', 'table-scroll');
  const tables = createTableView(tableRoot, {
    onToggleFold: (rows) => {
      for (const row of rows) openRows.add(row);
      redraw();
    },
    onCommentSheet: (unit) => onCommentUnit(unit, current),
    onChangeAction: (action) => onChangeAction(action, current),
  });

  const settingsRoot = element('div', 'settings-file-scroll');
  const settingsList = createSettingsFileView(settingsRoot, {
    onCommentUnit: (unit) => onCommentUnit(unit, current),
    onChangeAction: (action) => onChangeAction(action, current),
  });
  const wordRoot = element('div', 'word-scroll');
  const wordProse = createProseView(wordRoot, proseCallbacks);
  const slidesRoot = element('div', 'slides-scroll');
  const slides = createSlidesView(slidesRoot, {
    onToggleFold: (rows) => {
      for (const row of rows) openRows.add(row);
      redraw();
    },
    onCommentUnit: (unit) => onCommentUnit(unit, current),
  });
  const pdfRoot = element('div', 'pdf-scroll');
  const pdfs = createPdfView(pdfRoot, {
    onToggleFold: (rows) => {
      for (const row of rows) openRows.add(row);
      redraw();
    },
    onLayoutChange: changeImageLayout,
    onCommentUnit: (unit) => onCommentUnit(unit, current),
  });
  const notebookRoot = element('div', 'notebook-scroll');
  const notebooks = createNotebookView(notebookRoot, {
    renderLines: cellRows,
    onToggleFold: (rows) => {
      for (const row of rows) openRows.add(row);
      redraw();
    },
    onLayoutChange: changeImageLayout,
    onCommentUnit: (unit) => onCommentUnit(unit, current),
  });

  let words = WORDS.gitTerms;
  let layout = 'unified';
  let imageLayout = 'sideBySide';
  let current = null;
  // the change the header shows, and whether the body shows that its diff loads
  let headed = null;
  let loading = false;
  let revealed = false;
  let target = null;
  let reportedLines = '[]';
  let selectionTimer;
  let notes = [];
  let noteCount = 0;
  let currentNote = null;
  let comments = [];
  // comments from older versions, each with its card's line naming that version; only prose views show them
  let older = [];
  let editor = null;
  let currentComment = null;
  let drawnEditor = null;
  // the unit each comment shown under a settings entry, notebook cell, slide or PDF page is under, by its key; the editor's is under null
  let unitOfComment = new Map();
  let commenting = true;
  let fileActions = false;
  // the chooser's state, whether its choice waits for the mode, and an item view's opened folds' rows and highlighted target
  let choice = null;
  let choosing = false;
  let codeButton = null;
  // whether the header offers Quick Look, and the change whose versions the app is opening
  let quickLook = false;
  let opening = null;
  const openRows = new Set();
  let itemTarget = null;
  let revealTarget = false;

  // cards under rows take their scroller's visible width, which leaves out a scroll bar, and their heights follow it
  const fitting = new ResizeObserver((entries) => {
    if (entries.map(({ target }) => fitWidth(target)).includes(true)) alignNotes();
  });
  const showsProse = () => current?.view.kind === 'prose';
  const showsImage = () => current?.view.kind === 'image';
  const showsTable = () => current?.view.kind === 'table';
  const showsSettings = () => current?.view.kind === 'settings';
  const showsNotebook = () => current?.view.kind === 'notebook';
  const showsWord = () => current?.view.kind === 'word';
  const showsSlides = () => current?.view.kind === 'slides';
  const showsPdf = () => current?.view.kind === 'pdf';
  const showsItems = () => ITEM_VIEWS.has(current?.view.kind);
  const shownUnits = () => (showsSettings() ? settingsList : showsNotebook() ? notebooks : showsSlides() ? slides : showsPdf() ? pdfs : null);
  const shownProse = () => (showsProse() ? prose : showsWord() ? wordProse : null);
  const showsRows = () =>
    current?.view.kind === 'lines' && (current.result.state === 'text' || (current.result.state === 'large' && revealed));
  const card = ({ note, inDiff = true }, placement) => {
    const label = noteLabel(note, { placement, inDiff }, words);
    if (note.kept === true) return keptNoteCard(note, { label, images: keptImages, words });
    return noteCard(note, { label, count: noteCount, current: note.number === currentNote, onSelect: onSelectNote });
  };
  const noteCards = () => body.querySelectorAll('.note-card');
  // an editor taller or shorter after typing or resizing, or a kept note whose image loaded, changes its row's height in its column
  const growing = new ResizeObserver(() => alignNotes());
  const editing = (items, state) => (state !== null && items.some((comment) => comment.key === state.key) ? state : null);
  const commentItem = ({ comment, located }, placement, from = null) =>
    commentNode(comment, {
      label: commentLabel(comment, { placement, located }, words),
      from,
      located,
      current: comment.key === currentComment,
      quoted: placement !== 'under',
      editor,
      actions: commentActions,
      words,
    });

  function showHeader(change) {
    headed = change;
    header.hidden = change === null;
    title.replaceChildren(...(change === null ? [] : headerContent(change, words, embedded)));
    previewButton.hidden = change === null || !previewOffer(change);
    previewButton.textContent = words.site.preview;
    previewButton.title = words.site.previewTitle;
    showQuickLookButton();
    showActionsButton();
  }

  function showQuickLookButton() {
    quickLookButton.hidden = headed === null || !quickLook;
    quickLookButton.disabled = opening !== null && opening.path === headed?.path;
    quickLookButton.textContent = words.quickLook.button;
    quickLookButton.title = ['A', 'D'].includes(headed?.status) ? words.quickLook.openOne : words.quickLook.openBoth;
  }

  // a binary file has no lines to lay out, so its toggle leaves its room to Quick Look
  function showToggle() {
    toggle.hidden = current !== null && (current.view.kind !== 'lines' || (quickLook && current.result.state === 'binary'));
  }

  function showActionsButton() {
    actionsButton.hidden = headed === null || !fileActions || !fileActionsOffer(headed);
    actionsButton.title = words.versionActions.fileActions;
    actionsButton.setAttribute('aria-label', words.versionActions.fileActions);
  }

  function showChooser() {
    chooser.hidden = choice === null;
    chooser.title = choice?.title ?? '';
    chooser.setAttribute('aria-label', words.views.chooser);
    chooser.replaceChildren(
      ...(choice?.options ?? []).map((option) => {
        const button = element('button', '', option.label);
        button.setAttribute('aria-pressed', String(option.on === choice.on));
        button.disabled = choosing;
        button.addEventListener('click', () => {
          if (option.on === choice.on || choosing) return;
          choosing = true;
          showChooser();
          onChooseView(choice.tool, option.on);
        });
        return button;
      }),
    );
    if (codeButton !== null) codeButton.disabled = choosing || choice === null;
  }

  function codeLine(change) {
    const line = element('div', 'shown-text-line');
    if (change.added != null && change.deleted != null) {
      line.append(element('span', 'shown-text-count', fill(words.shownText.codeLine, { count: change.added + change.deleted })));
    }
    codeButton = element('button', 'shown-text-code', words.shownText.showCode);
    codeButton.disabled = choosing || choice === null;
    codeButton.addEventListener('click', () => {
      if (choice === null || choosing) return;
      choosing = true;
      showChooser();
      onChooseView(choice.tool, false);
    });
    line.append(codeButton);
    return line;
  }

  function showMessage(change, text, error = false) {
    current = null;
    target = null;
    itemTarget = null;
    loading = false;
    choice = null;
    quickLook = false;
    showChooser();
    showHeader(change);
    showToggle();
    commentButton.hidden = true;
    body.replaceChildren(element('div', error ? 'pane-message error' : 'pane-message', text));
    resetLines();
  }

  function reportLines(positions) {
    const key = JSON.stringify(positions);
    if (key === reportedLines) return;
    reportedLines = key;
    if (positions.length > 0) onActivate();
    onSelectLines(positions);
  }

  function resetLines() {
    clearTimeout(selectionTimer);
    reportLines([]);
  }

  // the cards under the items holding their rows, by item index: notes, then line comments, each in their rows' order; `itemAt(row)` finds the
  // item's index, and cards whose row is in none go to `top`
  function cardsUnder(itemAt, placed, placedComments = null, top = []) {
    const byItem = new Map();
    const add = (under, node) => {
      const keys = [...under.keys()].sort((a, b) => Number(a.split(':')[1]) - Number(b.split(':')[1]));
      for (const key of keys) {
        const at = itemAt(Number(key.split(':')[1]));
        if (at === null) top.push(...under.get(key).map((entry) => node(entry, 'top')));
        else byItem.set(at, [...(byItem.get(at) ?? []), ...under.get(key).map((entry) => node(entry, 'under'))]);
      }
    };
    add(placed.under, card);
    if (placedComments !== null) add(placedComments.under, commentItem);
    return byItem;
  }

  // a prose, table or notebook view's finder for `cardsUnder` and `targeted`: the item showing a row or the nearest before it
  const itemAtRow = (items) => (row) => (items.length === 0 ? null : itemOfRow(items, row));

  // the items holding a target's rows
  function targeted(itemAt) {
    return new Set((itemTarget ?? []).map(({ index }) => itemAt(index)).filter((at) => at !== null));
  }

  // quoted comments sit beside their quote's first item, line comments under their row's item (in code and translations the item showing it, else the
  // top); Undo this and Keep this show on changes while comments can be added and no editor holds text; a Word document's notes are at the top
  function renderProse(top, placed, rows) {
    const { prose: model, docKind } = current.view;
    const [view, root] = showsWord() ? [wordProse, wordRoot] : [prose, proseRoot];
    const exact = docKind === 'code' || docKind === 'translations';
    const itemAt = exact ? (row) => itemShowingRow(model.items, row) : itemAtRow(model.items);
    const highlight = targeted(itemAt);
    const olderOnes = older.map(({ comment }) => comment);
    const placedComments = placeProseComments(model.items, current.file, comments, rows, olderOnes, { exact });
    const from = ({ comment, elsewhere }) => (elsewhere ? older.find((entry) => entry.comment === comment).from : null);
    if (docKind === 'code') top.unshift(codeLine(current.change));
    const empty = exact ? emptyState(model.items) : null;
    if (empty !== null) {
      // the texts don't show, so the cards under them and the comments beside them go to the top
      const shownTop = [...top];
      cardsUnder(() => null, placed, null, shownTop);
      shownTop.push(...[...placedComments.top, ...placedComments.beside].map((entry) => commentItem(entry, 'top', from(entry))));
      const message = words[docKind === 'code' ? 'shownText' : 'translations'][empty];
      body.replaceChildren(withTop(shownTop, element('div', 'pane-message', message)));
      return;
    }
    const beside = placedComments.beside.map((entry) => ({
      key: entry.comment.key,
      item: entry.item,
      node: commentItem(entry, entry.located.state === 'found' ? 'beside' : 'under', from(entry)),
      ranges: entry.ranges,
      side: entry.elsewhere ? 'new' : entry.comment.side,
    }));
    const topNodes = showsWord() && current.view.tracked ? [element('div', 'word-tracked', words.word.tracked), ...top] : top;
    const cards = cardsUnder(itemAt, placed, null, topNodes);
    view.show({
      prose: model,
      docKind: showsWord() ? 'word' : docKind,
      words,
      top: topNodes,
      cards,
      highlight,
      openRows: openedRows(),
      loadImage: current.view.loadImage,
      comments: { top: placedComments.top.map((entry) => commentItem(entry, 'top', from(entry))), beside },
      current: currentComment,
      changes: commenting && !holdsText(editor) && model.status === 'changed',
    });
    body.replaceChildren(root);
    view.layout();
  }

  function openedRows() {
    return [...openRows, ...(itemTarget ?? []).map(({ index }) => index)];
  }

  // a CSV's items take the notes under their rows and a target's highlight, and a workbook's notes are at the top; comments go under rows or sheets'
  // headings, or at the top, as `placeTableComments` places them; Undo this and Keep this show as in prose
  function renderTable(top, placed, rows) {
    const table = current.view;
    const csv = table.sheets.length === 1 && table.sheets[0].name === null;
    const items = csv ? gridItems(table.sheets[0].table) : [];
    const cards = rows ? cardsUnder(itemAtRow(items), placed) : new Map();
    const placedComments = placeTableComments(table, current.file, comments, rows);
    const nodes = (entries) => entries.map((entry) => commentItem(entry, 'under'));
    const under = new Map([...placedComments.under].map(([sheet, byItem]) => [sheet, new Map([...byItem].map(([at, entries]) => [at, nodes(entries)]))]));
    const headings = new Map([...placedComments.headings].map(([sheet, entries]) => [sheet, nodes(entries)]));
    tables.show({
      table,
      words,
      top: [...top, ...placedComments.top.map((entry) => commentItem(entry, 'top'))],
      cards,
      highlight: targeted(itemAtRow(items)),
      openRows: openedRows(),
      comments: { under, headings, highlights: placedComments.highlights },
      current: currentComment,
      changes: commenting && !holdsText(editor) && table.status === 'changed',
      selectable: commenting,
    });
    body.replaceChildren(tableRoot);
  }

  // an entry takes the notes and a target's highlight on its rows, then its comments as `placeUnitComments` places them; notes on rows in no entry go
  // to the top with their lines; Undo this and Keep this show while comments can be added and no editor holds text
  function renderSettings(top, placed, rows) {
    const { settings } = current.view;
    const entryAt = (row) => {
      const entry = entryOfRow(settings.entries, row);
      return entry === null ? null : settings.entries.indexOf(entry);
    };
    const { top: shownTop, cards } = unitCards(entryAt, top, placed, rows);
    const outlined = currentUnit();
    const changes = commenting && !holdsText(editor);
    settingsList.show({ settings, words, top: shownTop, cards, highlight: targeted(entryAt), current: outlined, changes, commenting });
    body.replaceChildren(settingsRoot);
  }

  // a cell takes the notes under its rows and a target's highlight, then its comments; the view's comparisons follow the window's image layout
  function renderNotebook(top, placed, rows) {
    const { notebook, loadImage } = current.view;
    const itemAt = itemAtRow(notebook.items);
    const { top: shownTop, cards } = unitCards(itemAt, top, placed, rows);
    notebooks.show({
      notebook,
      words,
      top: shownTop,
      cards,
      highlight: targeted(itemAt),
      current: currentUnit(),
      commenting,
      openRows: openedRows(),
      imageLayout,
      loadImage,
    });
    body.replaceChildren(notebookRoot);
  }

  // a units view's top cards and cards by unit: notes under their rows' unit, then comments as `placeUnitComments` places them
  function unitCards(unitAt, top, placed, rows) {
    const shownTop = [...top];
    const cards = rows ? cardsUnder(unitAt, placed, null, shownTop) : new Map();
    const placedComments = placeUnitComments(current.view, current.file, comments, rows);
    shownTop.push(...placedComments.top.map((entry) => commentItem(entry, 'top')));
    unitOfComment = new Map();
    for (const [at, entries] of placedComments.under) {
      cards.set(at, [...(cards.get(at) ?? []), ...entries.map((entry) => commentItem(entry, 'under'))]);
      for (const { comment } of entries) unitOfComment.set(comment.key, at);
    }
    return { top: shownTop, cards };
  }

  // the unit to outline: the editor's when it's under one, else the current comment's
  function currentUnit() {
    if (editor?.key === null && unitOfComment.has(null)) return unitOfComment.get(null);
    return unitOfComment.get(currentComment) ?? null;
  }

  // a deck's slides under its top lines and notes, which are on the whole file; comments go at their slides' ends or at the top
  function renderSlides(top) {
    const { slides: model, loadImage } = current.view;
    const { top: shownTop, cards } = unitCards(null, top, null, false);
    slides.show({ slides: model, words, top: shownTop, cards, current: currentUnit(), commenting, openRows: [...openRows], loadImage });
    body.replaceChildren(slidesRoot);
  }

  // a PDF's pages under its top lines and notes, its root in place first so its pages find their scroller; comments go under their pages or at the top
  function renderPdf(top) {
    const { pdf, loadPage } = current.view;
    const { top: shownTop, cards } = unitCards(null, top, null, false);
    body.replaceChildren(pdfRoot);
    pdfs.show({ pdf, words, top: shownTop, cards, current: currentUnit(), commenting, openRows: [...openRows], imageLayout, loadPage });
  }

  function setImageLayout(value) {
    imageLayout = value;
    images.setLayout(value);
    notebooks.setImageLayout(value);
    pdfs.setImageLayout(value);
  }

  function render() {
    const { change, file, result, view } = current;
    const rows = (showsRows() || showsItems()) && file.hunks.length > 0;
    const placed = placeNotes(file, notes, rows);
    const placedComments = shownProse() !== null || showsTable() || shownUnits() !== null ? null : placeComments(file, comments, rows);
    const top = placed.top.map((entry) => card(entry, 'top'));
    if (placedComments !== null) top.push(...placedComments.top.map((entry) => commentItem(entry, 'top')));
    const viewName = TOOL_NAMES[viewTool(fileKind(change))];
    if (view.tooLong) top.unshift(element('div', 'diff-fallback', fill(words.views.tooLong, { view: viewName })));
    if (view.reason) top.unshift(element('div', 'diff-fallback', fill(words.images[view.reason], { view: viewName })));
    if (view.unreadable) {
      const { reason, line } = view.unreadable;
      top.unshift(element('div', 'diff-fallback', fill(words.tables.unreadable, { reason: words.tableReasons[reason], line })));
    }
    if (view.unreadableWorkbook) {
      const reason = words.tableReasons[view.unreadableWorkbook];
      top.unshift(element('div', 'diff-fallback', fill(words.tables.unreadableWorkbook, { reason })));
    }
    if (view.unreadableSettings) {
      const { side, reason, line } = view.unreadableSettings;
      const values = { reason: words.settingsReasons[reason], side: words.settings[side === 'old' ? 'oldSide' : 'newSide'], line };
      top.unshift(element('div', 'diff-fallback', fill(words.settings.unreadable, values)));
    }
    if (view.unreadableNotebook) {
      const { side, reason, line, field } = view.unreadableNotebook;
      const values = { reason: fill(words.notebookReasons[reason], { line, field }), side: words.notebooks[side === 'old' ? 'oldSide' : 'newSide'] };
      top.unshift(element('div', 'diff-fallback', fill(words.notebooks.unreadable, values)));
    }
    if (view.unreadableTranslations) {
      const { side, reason, line } = view.unreadableTranslations;
      const values = { reason: words.translationReasons[reason], side: words.translations[side === 'old' ? 'oldSide' : 'newSide'], line };
      top.unshift(element('div', 'diff-fallback', fill(words.translations.unreadable, values)));
    }
    if (view.tooMuchText) top.unshift(element('div', 'diff-fallback', fill(words.views.tooMuchText, { view: viewName })));
    if (view.pdfReason) top.unshift(element('div', 'diff-fallback', fill(words.pages[view.pdfReason], { view: viewName })));
    if (view.quickLook) {
      top.unshift(element('div', 'diff-fallback', fill(words.quickLook[view.quickLook] ?? words.images[view.quickLook], { view: viewName })));
    }
    if (view.unreadableOffice) {
      const { kind, reason, part, line } = view.unreadableOffice;
      const values = { reason: words.officeReasons[reason] ?? words.tableReasons[reason], part, line };
      top.unshift(element('div', 'diff-fallback', fill(words[kind][part === null || line === null ? 'unreadable' : 'unreadableAt'], values)));
    }
    if (shownProse() !== null) {
      renderProse(top, placed, rows);
    } else if (showsTable()) {
      renderTable(top, placed, rows);
    } else if (showsSettings()) {
      renderSettings(top, placed, rows);
    } else if (showsNotebook()) {
      renderNotebook(top, placed, rows);
    } else if (showsSlides()) {
      renderSlides(top);
    } else if (showsPdf()) {
      renderPdf(top);
    } else if (showsImage()) {
      images.show({ compare: view.compare, words, top });
      body.replaceChildren(imageRoot);
    } else if (rows) {
      // notes come before comments under the same row
      const under = (position, side) => {
        const key = `${position.hunk}:${position.index}`;
        const onSide = (entry) => side === null || entry.side === side;
        return [
          ...(placed.under.get(key) ?? []).filter(onSide).map((entry) => card(entry, 'under')),
          ...(placedComments.under.get(key) ?? []).filter(onSide).map((entry) => commentItem(entry, 'under')),
        ];
      };
      body.replaceChildren(rowsView(file, layout, top, under));
    } else if (showsRows()) {
      body.replaceChildren(withTop(top, element('div', 'pane-message', 'No content changes')));
    } else {
      const view = stateView(change, result, words, () => {
        revealed = true;
        render();
      });
      body.replaceChildren(withTop(top, view));
    }
    fitting.disconnect();
    if (rows && (top.length > 0 || notes.length + comments.length > 0)) {
      for (const scroller of body.querySelectorAll(layout === 'split' ? '.diff-side' : '.diff-scroll')) {
        fitWidth(scroller);
        fitting.observe(scroller);
      }
    }
    growing.disconnect();
    const editorNode = body.querySelector('.comment-editor');
    if (editorNode !== null) growing.observe(editorNode);
    for (const keptCard of body.querySelectorAll('.kept-note')) growing.observe(keptCard);
    // an editor drawn for the first time scrolls into view once a redraw has restored the scroll position
    const drawn = editorNode === null ? null : editor;
    if (drawn !== null && (drawnEditor?.key !== drawn.key || drawnEditor?.place !== drawn.place)) {
      queueMicrotask(() => editorNode.scrollIntoView({ block: 'nearest' }));
    }
    drawnEditor = drawn;
    alignNotes();
    resetLines();
    if (target !== null && showsRows()) {
      selectRows(body, layout, target);
      target = null;
    }
  }

  function revealItemTarget() {
    if (revealTarget && showsProse()) prose.revealHighlight();
    if (revealTarget && showsTable()) tables.revealHighlight();
    if (revealTarget && showsSettings()) settingsList.revealHighlight();
    if (revealTarget && showsNotebook()) notebooks.revealHighlight();
    revealTarget = false;
  }

  function clearSelection() {
    const selection = document.getSelection();
    if (selection !== null && body.contains(selection.anchorNode)) selection.removeAllRanges();
  }

  function redraw() {
    clearSelection();
    const scrolled = () => [...body.querySelectorAll(SCROLLERS)];
    const positions = scrolled().map((node) => [node.scrollTop, node.scrollLeft]);
    render();
    scrolled().forEach((node, at) => {
      if (at < positions.length) [node.scrollTop, node.scrollLeft] = positions[at];
    });
    revealItemTarget();
  }

  // cards under a split row leave the same height in both columns, so the rows on both sides stay aligned
  function alignNotes() {
    const columns = body.querySelectorAll('.diff-split .diff-lines');
    if (columns.length !== 2) return;
    const [left, right] = [...columns].map((column) => [...column.children].filter((child) => child.classList.contains('diff-notes')));
    for (const slot of [...left, ...right]) slot.style.minHeight = '';
    const heights = left.map((slot, at) => Math.max(slot.getBoundingClientRect().height, right[at].getBoundingClientRect().height));
    left.forEach((slot, at) => {
      slot.style.minHeight = right[at].style.minHeight = `${heights[at]}px`;
    });
  }

  function setLayout(value) {
    layout = value;
    for (const [option, button] of buttons) button.setAttribute('aria-pressed', String(option === layout));
    if (showsRows()) render();
  }

  function toggleLayout() {
    setLayout(layout === 'unified' ? 'split' : 'unified');
    onLayoutChange(layout);
  }

  function showLoading(change) {
    showMessage(change, words.diff.loading);
    loading = true;
  }

  function setCards({ notes: fileNotes = [], count = 0, comments: fileComments = [], older: fileOlder = [], editor: editorState = null }) {
    [notes, noteCount, comments, older, editor] = [fileNotes, count, fileComments, fileOlder, editorState];
  }

  // a right-click on a line row outside the selection selects that whole row; buttons, cards and the editor report nothing
  function showMenu(event) {
    if (event.target.closest('button, .note-card, .comment-card, .comment-editor') !== null) return;
    const row = event.target.closest('.diff-row[data-hunk]');
    if (row !== null && !selectedRowNodes(body).includes(row)) {
      selectNodes(row, row);
      clearTimeout(selectionTimer);
      reportLines(selectedPositions(body));
    }
    event.preventDefault();
    const selection = document.getSelection();
    const hasText = selection !== null && !selection.isCollapsed && root.contains(selection.anchorNode) && root.contains(selection.focusNode);
    onContextMenu({ x: event.clientX, y: event.clientY, hasText, header: header.contains(event.target) });
  }

  function selectionChanged() {
    clearTimeout(selectionTimer);
    selectionTimer = setTimeout(() => reportLines(selectedPositions(body)), SELECTION_DELAY);
  }

  setLayout(layout);
  toggle.setAttribute('aria-label', words.diff.layout);
  root.addEventListener('contextmenu', showMenu);
  root.addEventListener('mousedown', () => onActivate());
  document.addEventListener('selectionchange', selectionChanged);

  return {
    /** Shows that no file is selected. */
    clear() {
      showMessage(null, 'Select a file');
    },
    /** Shows a change's header and a loading indicator in place of its diff. */
    showLoading,
    /** Shows a change's header and an error's message in place of its diff. */
    showError(change, text) {
      showMessage(change, text, true);
    },
    /** Shows a change as its classification says, by `view`, with the file's notes of a set of `count`, comments and editor; selects or highlights a target. */
    show(change, file, result, lineTarget = null, cards = {}, view = { kind: 'lines' }) {
      current = { change, file, result, view };
      revealed = false;
      openRows.clear();
      tables.clearSelection();
      // a large diff keeps the target until the user reveals it; an item view highlights its items until another target
      const lines = result.state === 'text' || result.state === 'large' ? lineTarget : null;
      target = view.kind === 'lines' ? lines : null;
      itemTarget = ITEM_VIEWS.has(view.kind) ? (lines?.positions ?? null) : null;
      revealTarget = itemTarget !== null;
      setCards(cards);
      showHeader(change);
      showToggle();
      commentButton.hidden = !commenting;
      proseRoot.scrollTop = 0;
      tableRoot.scrollTop = 0;
      tableRoot.scrollLeft = 0;
      settingsRoot.scrollTop = 0;
      notebookRoot.scrollTop = 0;
      wordRoot.scrollTop = 0;
      slidesRoot.scrollTop = 0;
      pdfRoot.scrollTop = 0;
      render();
      revealItemTarget();
    },
    /** Redraws the shown file with a new patch, its cards and `view`, keeping the scroll position, opened folds and a large diff the user showed. */
    update(change, file, result, cards = {}, view = { kind: 'lines' }) {
      current = { change, file, result, view };
      target = null;
      itemTarget = null;
      setCards(cards);
      showHeader(change);
      showToggle();
      commentButton.hidden = !commenting;
      redraw();
    },
    /** Shows a `chooserState` in the header, enabled again after a choice, or hides the chooser for null. */
    setChooser(state) {
      choice = state;
      choosing = false;
      showChooser();
    },
    /** Shows the Quick Look button in the header while `offered`. */
    setQuickLook(offered) {
      quickLook = offered;
      showQuickLookButton();
      showToggle();
    },
    /** Replaces the shown file's notes, of a set of `count`, and redraws in place as `update` does; does nothing when they are the same. */
    setNotes(fileNotes, count = 0) {
      if (count === noteCount && fileNotes.length === notes.length && fileNotes.every((note, at) => note === notes[at])) return;
      [notes, noteCount] = [fileNotes, count];
      if (current !== null) redraw();
    },
    /** Replaces the shown file's comments, older ones as `{ comment, from }`, and the editor, redrawing as `update` does when what's drawn changed. */
    setComments(fileComments, editorState, fileOlder = []) {
      const same =
        fileComments.length === comments.length &&
        fileComments.every((comment, at) => comment === comments[at]) &&
        fileOlder.length === older.length &&
        fileOlder.every((entry, at) => entry.comment === older[at].comment && entry.from === older[at].from);
      const all = (own, earlier) => [...own, ...earlier.map(({ comment }) => comment)];
      const [before, after] = [editing(all(comments, older), editor), editing(all(fileComments, fileOlder), editorState)];
      [comments, older, editor] = [fileComments, fileOlder, editorState];
      if (same && before?.key === after?.key && before?.place === after?.place) return;
      if (current !== null) redraw();
    },
    /** Shows the Comment button on a shown diff while `on`, else never. */
    setCommenting(on) {
      const changed = on !== commenting;
      commenting = on;
      commentButton.hidden = !on || current === null;
      // a table, settings or notebook view's selection and controls follow it
      if (changed && (showsTable() || shownUnits() !== null)) redraw();
    },
    /** Shows the ⋯ button in the header of a change that offers file actions while `on`, else never. */
    setFileActions(on) {
      fileActions = on;
      showActionsButton();
    },
    /** Highlights the card and quote of comment `key`, or none for null, without redrawing. */
    setCurrentComment(key) {
      currentComment = key;
      for (const node of body.querySelectorAll('.comment-card')) node.classList.toggle('current', node.dataset.comment === String(key));
      shownProse()?.setCurrent(key);
      if (showsTable()) tables.setCurrent(key);
      shownUnits()?.setCurrent(currentUnit());
    },
    /** Scrolls comment `key`'s first quote mark, first highlighted cell or unit, then its card or editor, into view; false when it shows neither. */
    revealComment(key) {
      shownProse()?.revealQuote(key);
      if (showsTable()) tables.revealComment(key);
      if (unitOfComment.has(key)) shownUnits()?.revealUnit(unitOfComment.get(key));
      const node = [...body.querySelectorAll('[data-comment]')].find((candidate) => candidate.dataset.comment === String(key));
      node?.scrollIntoView({ block: 'nearest' });
      return node !== undefined;
    },
    /** The shown file view's mark: selected text by item, or selected cells, with its rectangle in the page's viewport; null when it holds none. */
    selectedMark() {
      const texts = shownProse() ?? shownUnits();
      const mark = texts !== null ? texts.selectedRuns() : showsTable() ? tables.selectedCells() : null;
      if (mark === null) return null;
      return texts !== null ? { kind: 'runs', ...mark } : { kind: 'cells', ...mark };
    },
    /** Clears the shown file view's cell selection, once a comment is made from it. */
    clearMark() {
      if (showsTable()) tables.clearSelection();
    },
    /** Returns the selected diff lines' positions, and the split layout's column holding them all, `old` or `new`, else null; none in a file view. */
    selectedRows() {
      if (showsItems() || showsImage()) return { positions: [], column: null };
      const rows = selectedRowNodes(body);
      const columns = [...body.querySelectorAll('.diff-split .diff-lines')];
      const sides = new Set(rows.map((row) => ['old', 'new'][columns.indexOf(row.parentElement)] ?? null));
      const column = sides.size === 1 ? [...sides][0] : null;
      return { positions: rows.map(rowPosition), column };
    },
    /** Highlights the card of note `number`, or none for null, without redrawing. */
    setCurrentNote(number) {
      currentNote = number;
      for (const node of noteCards()) node.classList.toggle('current', Number(node.dataset.note) === number);
    },
    /** Selects a target's rows in the shown diff, or highlights a file view's items, and scrolls to them; keeps it for a large diff. */
    select(lineTarget) {
      if (showsItems()) {
        itemTarget = lineTarget?.positions ?? null;
        revealTarget = itemTarget !== null;
        redraw();
        return;
      }
      target = lineTarget;
      if (target === null) clearSelection();
      if (target === null || !showsRows()) return;
      selectRows(body, layout, target);
      target = null;
    },
    /** Scrolls the card of note `number` into view; returns false when the diff shows none. */
    revealNote(number) {
      const node = [...noteCards()].find((candidate) => Number(candidate.dataset.note) === number);
      node?.scrollIntoView({ block: 'nearest' });
      return node !== undefined;
    },
    /** Shows diffs in a layout, `unified` or `split`, without reporting it to `onLayoutChange`. */
    setLayout,
    /** Shows changed images in a layout, `sideBySide` or `blend`, without reporting it to `onImageLayoutChange`. */
    setImageLayout,
    /** Switches to the other layout and reports it to `onLayoutChange`. */
    toggleLayout,
    /** Redraws the pane's texts in the window's words, as `update` redraws the shown file. */
    setWords(next) {
      words = next;
      toggle.setAttribute('aria-label', words.diff.layout);
      showHeader(headed);
      showChooser();
      if (current !== null) redraw();
      else if (loading) showLoading(headed);
    },
    /** Reports a selection change to `onSelectLines` now instead of after the selection delay. */
    flushSelection() {
      clearTimeout(selectionTimer);
      reportLines(selectedPositions(body));
    },
    /** Stops following the document's selection and the view's sizes, for a view whose root leaves the page. */
    dispose() {
      document.removeEventListener('selectionchange', selectionChanged);
      clearTimeout(selectionTimer);
      fitting.disconnect();
      growing.disconnect();
      prose.dispose();
      wordProse.dispose();
      tables.dispose();
      slides.dispose();
      pdfs.dispose();
    },
  };
}

/** A section's header before its file loads: the path, with its folders dimmed, the status and the line counts. */
export function sectionHeader(change, words) {
  const header = element('div', 'diff-header');
  const title = element('div', 'diff-title');
  title.append(...headerContent(change, words, true));
  header.append(title);
  return header;
}

// a section's header dims the path's folders
function headerContent(change, words, folders) {
  const path = element('span', 'diff-path');
  if (change.oldPath !== null) path.append(element('span', 'diff-old-path', `${change.oldPath} → `));
  const name = change.path.lastIndexOf('/') + 1;
  if (folders && name > 0) path.append(element('span', 'diff-folder', change.path.slice(0, name)), change.path.slice(name));
  else path.append(change.path);
  path.title = change.oldPath === null ? change.path : `${change.oldPath} → ${change.path}`;
  const status = element('span', `diff-status status-${change.conflicted ? 'U' : change.status}`, statusText(change, words));
  const counts = element('span', 'file-counts');
  if (change.untracked) {
    counts.append(element('span', 'file-untracked', change.repository ? words.change.repository : words.change.untracked));
  } else if (change.added === null) {
    counts.append(element('span', 'file-binary', 'binary'));
  } else {
    counts.append(element('span', change.added ? 'file-added' : 'file-zero', `+${change.added}`));
    counts.append(element('span', change.deleted ? 'file-deleted' : 'file-zero', `−${change.deleted}`));
  }
  return [path, status, counts];
}

function statusText(change, words) {
  if (change.conflicted) return 'Conflicted';
  if (change.untracked) return fill(words.change.untrackedStatus, { status: STATUS_TITLES[change.status] });
  return STATUS_TITLES[change.status] + (change.similarity === null ? '' : `, ${change.similarity}% similar`);
}

function rowsView(file, layout, top, under) {
  const scroll = element('div', `diff-scroll diff-${layout}`);
  // hunks come in file order, so the last one holds the highest line numbers
  const { oldStart, oldCount, newStart, newCount } = file.hunks.at(-1);
  const digits = String(Math.max(oldStart + oldCount, newStart + newCount) - 1).length;
  scroll.style.setProperty('--diff-digits', String(Math.max(digits, MIN_DIGITS)));
  const positions = linePositions(file);
  if (layout === 'unified') {
    const lines = element('div', 'diff-lines');
    if (top.length > 0) lines.append(notesBlock(top, 'diff-notes-top'));
    for (const row of unifiedRows(file)) {
      if (row.type === 'hunk') {
        lines.append(hunkRow(row.header, 2));
        continue;
      }
      const position = positions.get(row.line);
      lines.append(lineRow(row.line, row.ranges, [row.line.oldLine, row.line.newLine], position));
      const cards = under(position, null);
      if (cards.length > 0) lines.append(notesBlock(cards));
    }
    scroll.append(lines);
    return scroll;
  }
  if (top.length > 0) scroll.append(notesBlock(top, 'diff-notes-top'));
  const [left, right] = [element('div', 'diff-lines'), element('div', 'diff-lines')];
  for (const row of splitRows(file)) {
    if (row.type === 'hunk') {
      left.append(hunkRow(row.header, 1));
      right.append(hunkRow('', 1));
      continue;
    }
    left.append(row.left ? lineRow(row.left.line, row.left.ranges, [row.left.line.oldLine], positions.get(row.left.line)) : fillerRow());
    right.append(row.right ? lineRow(row.right.line, row.right.ranges, [row.right.line.newLine], positions.get(row.right.line)) : fillerRow());
    const oldCards = row.left ? under(positions.get(row.left.line), 'old') : [];
    const newCards = row.right ? under(positions.get(row.right.line), 'new') : [];
    // a column without cards holds an empty block, which alignNotes gives the other's height
    if (oldCards.length + newCards.length > 0) {
      left.append(notesBlock(oldCards));
      right.append(notesBlock(newCards));
    }
  }
  const sides = element('div', 'diff-sides');
  for (const lines of [left, right]) {
    const side = element('div', 'diff-side');
    side.append(lines);
    sides.append(side);
  }
  scroll.append(sides);
  return scroll;
}

// a notebook cell's patch as unified rows with word highlights, without the hunk header or the missing final line break; its rows hold no
// position, so selecting them selects none of the file's lines
function cellRows(file) {
  const node = element('div', 'notebook-lines');
  const { oldCount, newCount } = file.hunks[0];
  node.style.setProperty('--diff-digits', String(Math.max(String(Math.max(oldCount, newCount)).length, MIN_DIGITS)));
  const lines = element('div', 'diff-lines');
  for (const row of unifiedRows(file)) {
    if (row.type === 'line') lines.append(lineRow({ ...row.line, noNewline: false }, row.ranges, [row.line.oldLine, row.line.newLine], null));
  }
  node.append(lines);
  return node;
}

function fitWidth(scroller) {
  const width = `${scroller.clientWidth}px`;
  if (scroller.style.getPropertyValue('--diff-visible-width') === width) return false;
  scroller.style.setProperty('--diff-visible-width', width);
  return true;
}

function notesBlock(cards, modifier = '') {
  const block = element('div', `diff-notes ${modifier}`.trim());
  block.append(...cards);
  return block;
}

// cards at the top of a view without rows scroll with it
function withTop(top, view) {
  if (top.length === 0) return view;
  const stack = element('div', 'diff-stack');
  stack.append(notesBlock(top, 'diff-notes-top'), view);
  return stack;
}

function linePositions(file) {
  const positions = new Map();
  file.hunks.forEach((hunk, at) => hunk.lines.forEach((line, index) => positions.set(line, { hunk: at, index })));
  return positions;
}

function lineRow(line, ranges, numbers, position) {
  const row = element('div', `diff-row ${KIND_CLASSES[line.kind]}`);
  if (position !== null) {
    row.dataset.hunk = String(position.hunk);
    row.dataset.index = String(position.index);
  }
  const gutter = element('span', 'diff-gutter');
  for (const number of numbers) gutter.append(element('span', 'diff-num', number === null ? '' : String(number)));
  const code = element('span', 'diff-code');
  let at = 0;
  for (const [start, end] of ranges) {
    code.append(line.text.slice(at, start), element('span', 'diff-word', line.text.slice(start, end)));
    at = end;
  }
  code.append(line.text.slice(at));
  row.append(gutter, element('span', 'diff-sign', line.kind.trim()), code);
  if (line.noNewline) {
    const marker = element('span', 'diff-eof', '⊘');
    marker.title = 'No newline at end of file';
    row.append(marker);
  }
  return row;
}

function selectRows(container, layout, { side, positions }) {
  const columns = container.querySelectorAll('.diff-lines');
  const column = layout === 'split' && side === 'new' ? columns[1] : columns[0];
  const [first, last] = [positions[0], positions.at(-1)].map(({ hunk, index }) => column.querySelector(`.diff-row[data-hunk="${hunk}"][data-index="${index}"]`));
  selectNodes(first, last);
  first.scrollIntoView({ block: 'center', inline: 'nearest' });
}

// whole rows, so that a first or last row with empty code counts as selected
function selectNodes(first, last) {
  const range = document.createRange();
  range.setStartBefore(first);
  range.setEndAfter(last);
  const selection = document.getSelection();
  selection.removeAllRanges();
  selection.addRange(range);
}

function selectedPositions(container) {
  return selectedRowNodes(container).map(rowPosition);
}

function selectedRowNodes(container) {
  const selection = document.getSelection();
  if (selection === null || selection.isCollapsed) return [];
  const rows = container.querySelectorAll('.diff-row[data-hunk]');
  const selected = [];
  for (let at = 0; at < selection.rangeCount; at++) {
    const range = selection.getRangeAt(at);
    for (const row of rows) {
      if (isSelected(range, row)) selected.push(row);
    }
  }
  return selected;
}

function rowPosition(row) {
  return { hunk: Number(row.dataset.hunk), index: Number(row.dataset.index) };
}

// a row counts when the range holds a character of its code, or the whole row when its code is empty
function isSelected(range, row) {
  if (!range.intersectsNode(row)) return false;
  const code = row.querySelector('.diff-code');
  if (code.textContent === '') return range.comparePoint(row, 0) === 0 && range.comparePoint(row, row.childNodes.length) === 0;
  const part = document.createRange();
  part.selectNodeContents(code);
  if (range.compareBoundaryPoints(Range.START_TO_START, part) > 0) part.setStart(range.startContainer, range.startOffset);
  if (range.compareBoundaryPoints(Range.END_TO_END, part) < 0) part.setEnd(range.endContainer, range.endOffset);
  return part.toString() !== '';
}

function hunkRow(text, columns) {
  const row = element('div', 'diff-row diff-hunk');
  const gutter = element('span', 'diff-gutter');
  for (let column = 0; column < columns; column++) gutter.append(element('span', 'diff-num'));
  row.append(gutter, element('span', 'diff-sign'), element('span', 'diff-code', text));
  return row;
}

function fillerRow() {
  return element('div', 'diff-row diff-filler');
}

function stateView(change, result, words, reveal) {
  const view = element('div', 'diff-state');
  const { heading, detail } = describe(change, result, words);
  view.append(element('div', 'diff-state-title', heading));
  if (detail !== null) view.append(element('div', 'diff-state-detail', detail));
  if (result.state === 'large') {
    const button = element('button', '', words.diff.show);
    button.addEventListener('click', reveal);
    view.append(button);
  }
  return view;
}

function describe(change, result, words) {
  const verb = change.status === 'A' ? 'added' : change.status === 'D' ? 'deleted' : 'changed';
  switch (result.state) {
    case 'submodule':
      return { heading: `Submodule ${verb}`, detail: sides(result.oldCommit, result.newCommit, shortHash) };
    case 'lfs':
      return { heading: `Git LFS object ${verb}`, detail: sides(result.old, result.new, lfsSide) };
    case 'binary':
      return { heading: `Binary file ${verb}`, detail: sides(result.oldSize, result.newSize, formatSize) };
    case 'modeOnly':
      return { heading: 'File mode changed', detail: `${modeText(result.oldMode)} → ${modeText(result.newMode)}` };
    case 'unchangedRename':
      return { heading: `${change.status === 'C' ? 'Copied' : 'Renamed'} without content changes`, detail: null };
    case 'empty':
      return { heading: `Empty file ${verb}`, detail: null };
    case 'large':
      return { heading: words.diff.large, detail: `${result.lines.toLocaleString('en-US')} lines · ${formatSize(result.size)}` };
    case 'repository':
      return { heading: words.diff.repository, detail: "Heres doesn't show its files." };
    default:
      throw new Error(`No view for the diff state ${JSON.stringify(result.state)}`);
  }
}

function sides(old, updated, format) {
  if (old === null && updated === null) return null;
  if (old === null || updated === null) return format(old ?? updated);
  return `${format(old)} → ${format(updated)}`;
}

function lfsSide({ size, oid }) {
  return oid === null ? `${formatSize(size)}, not in LFS` : `${formatSize(size)} (${oid})`;
}

function modeText(mode) {
  return MODE_NAMES[mode] ? `${mode} (${MODE_NAMES[mode]})` : mode;
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
