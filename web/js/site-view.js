/** The Website view: the picker of affected pages, the address, navigation, width, layout, comment and folder controls, a box per side, and the margin. */

import { SITE_WIDTHS, framesRequest, pickerEntries, previewURL } from './site-preview.js';
import { fill } from './words.js';

const SIDES = ['before', 'after'];
const WIDTHS = ['desktop', 'phone'];
const LAYOUTS = ['sideBySide', 'single'];
const COMMANDS = [
  ['back', '‹'],
  ['forward', '›'],
  ['reload', '↻'],
];
// the report of a closed view, which sends no frames until it opens
const CLOSED = 'closed';

/** Draws the Website view in `root` and reports its frames as they change, none once closed; the callbacks run from its controls. */
export function createSiteView(root, { onFrames, onAddress, onCommand, onWidth, onLayout, onShownSide, onPin, onComment, onFolder, onClose }) {
  let shown = null;
  let reported = CLOSED;
  let lastWidth = 'desktop';
  // what the margin last drew, which it draws again only when one of them changes
  let drawn = null;
  // each side's URL drawn, and its state from the last preview event for that URL
  const sideStates = { before: null, after: null };

  const message = element('div', 'pane-message site-message');
  const picker = element('select', 'site-picker');
  const address = element('span', 'site-address');
  const commands = COMMANDS.map(([command, glyph]) => {
    const button = element('button', 'site-command', glyph);
    button.dataset.command = command;
    button.addEventListener('click', () => onCommand(command));
    return button;
  });
  const navigation = element('div', 'site-navigation');
  navigation.append(...commands);
  const widths = segmented(WIDTHS, (value) => onWidth(value));
  const layouts = segmented(LAYOUTS, (value) => onLayout(value));
  const shownSides = segmented(SIDES, (value) => onShownSide(value));
  const pin = element('button', 'site-pin');
  const comment = element('button', 'site-comment');
  const folder = element('select', 'site-folder');
  const close = element('button', 'site-close', '×');
  const chrome = element('div', 'site-chrome');
  chrome.append(picker, address, navigation, widths.node, layouts.node, shownSides.node, pin, comment, folder, close);
  const hint = element('div', 'site-hint');
  const sides = Object.fromEntries(SIDES.map((side) => [side, sideNode(side)]));
  const margin = element('div', 'site-margin');
  const boxes = element('div', 'site-sides');
  boxes.append(sides.before.node, sides.after.node, margin);
  root.classList.add('site-view');
  root.replaceChildren(chrome, hint, message, boxes);

  picker.addEventListener('change', () => onAddress(picker.value));
  folder.addEventListener('change', () => {
    const item = shown.folders[Number(folder.value)];
    // Other Folder… and the folder picked stay unchecked until the view shows the choice
    folder.value = String(shown.folders.findIndex((candidate) => candidate.checked));
    onFolder(item);
  });
  close.addEventListener('click', onClose);
  pin.addEventListener('click', onPin);
  comment.addEventListener('click', onComment);
  // the buttons take no focus, so the log keeps it
  for (const button of [...commands, pin, comment, close, ...widths.buttons, ...layouts.buttons, ...shownSides.buttons]) {
    button.addEventListener('mousedown', (event) => event.preventDefault());
  }

  const resized = new ResizeObserver(() => report());
  resized.observe(sides.before.box);
  resized.observe(sides.after.box);
  window.addEventListener('resize', () => report());
  // a popover or dialog over the view hides its live pages; toggle events don't bubble, and a dialog's open attribute tells when it shows
  document.addEventListener('toggle', () => report(), true);
  new MutationObserver(() => report()).observe(document.body, { subtree: true, attributes: true, attributeFilter: ['open'] });

  function sideNode(side) {
    const node = element('div', 'site-side');
    node.dataset.side = side;
    const label = element('div', 'site-side-label');
    const box = element('div', 'site-box');
    const url = element('div', 'site-box-url');
    const width = element('div', 'site-box-width');
    const status = element('div', 'site-box-status');
    const reload = element('button', 'site-box-reload');
    reload.addEventListener('click', () => onCommand('reload'));
    box.append(url, width, status, reload);
    node.append(label, box);
    return { node, label, box, url, width, status, reload };
  }

  function render() {
    const { state, words } = shown;
    const texts = words.site;
    root.setAttribute('aria-label', texts.view);
    const live = state === 'shown';
    message.hidden = live;
    message.classList.toggle('error', state === 'error');
    message.textContent = live ? '' : messageText(shown);
    for (const node of [picker, address, navigation, widths.node, layouts.node]) node.hidden = !live;
    boxes.hidden = !live;
    for (const button of commands) button.title = texts[button.dataset.command];
    for (const button of commands) button.setAttribute('aria-label', button.title);
    close.title = texts.close;
    close.setAttribute('aria-label', texts.close);
    picker.setAttribute('aria-label', texts.page);
    address.setAttribute('aria-label', texts.address);
    folder.setAttribute('aria-label', texts.folder);
    folder.hidden = state !== 'shown' && state !== 'noSite';
    if (!folder.hidden) showFolders(shown.folders, texts);
    widths.show(shown.width, texts, texts.width);
    layouts.show(shown.layout, texts, texts.layout);
    const single = live && shown.layout === 'single' && shown.sides.before !== null;
    shownSides.node.hidden = !single;
    shownSides.show(shown.shownSide, texts, texts.shownSide);
    showCommenting(live && shown.canComment, texts);
    if (live) showPages();
    showMargin(live ? shown.comments : null, single);
    report();
  }

  function showCommenting(on, texts) {
    pin.hidden = comment.hidden = !on;
    hint.hidden = !on || !shown.pinMode;
    Object.assign(pin, { textContent: texts.pin, title: texts.pinTitle });
    pin.setAttribute('aria-pressed', String(on && shown.pinMode));
    Object.assign(comment, { textContent: texts.comment, title: texts.commentTitle });
    hint.textContent = texts.pinHint;
  }

  // each shown side's cards under its label in side by side; null draws no margin and gives the sides the whole width
  function showMargin(comments, single) {
    margin.hidden = comments === null;
    const shownSide = single ? shown.shownSide : null;
    if (drawn !== null && drawn.comments === comments && drawn.shownSide === shownSide && drawn.words === shown.words) return;
    drawn = { comments, shownSide, words: shown.words };
    if (comments === null) {
      margin.replaceChildren();
      return;
    }
    margin.replaceChildren(
      ...SIDES.filter((side) => (shownSide ?? side) === side && comments[side].length > 0).flatMap((side) =>
        shownSide === null ? [element('div', 'site-margin-label', shown.words.site[side]), ...comments[side]] : comments[side],
      ),
    );
  }

  function showPages() {
    const { sides: versions, root: folderPath, addresses, generation, pages, current, words } = shown;
    const texts = words.site;
    const entries = pickerEntries(pages, current, folderPath);
    picker.replaceChildren(...entries.map((entry) => new Option(pickerText(entry, texts), entry.address, false, entry.current)));
    address.textContent = current;
    address.title = shown.title === null ? current : `${shown.title}\n${current}`;
    const single = shown.layout === 'single' && versions.before !== null;
    for (const side of SIDES) {
      const node = sides[side];
      node.node.hidden = single && shown.shownSide !== side;
      node.label.textContent = texts[side];
      const version = versions[side];
      if (version === null) {
        sideStates[side] = null;
        Object.assign(node.url, { textContent: texts.noBefore, title: '' });
        node.width.textContent = '';
        showStatus(node, null, texts);
        continue;
      }
      const url = previewURL(version, folderPath, addresses[side], generation);
      if (sideStates[side]?.url !== url) sideStates[side] = { url, address: addresses[side], state: 'loading', message: null };
      Object.assign(node.url, { textContent: url, title: url });
      node.width.textContent = fill(texts.boxWidth, { width: SITE_WIDTHS[shown.width] });
      showStatus(node, sideStates[side], texts);
    }
  }

  function showStatus(node, side, texts) {
    const state = side?.state ?? 'loaded';
    node.box.dataset.state = state;
    const text = { loading: () => fill(texts.loading, { address: side.address }), failed: () => side.message, stopped: () => texts.stopped }[state];
    node.status.textContent = text === undefined ? '' : text();
    node.status.hidden = text === undefined;
    node.reload.textContent = texts.reload;
    node.reload.hidden = state !== 'failed' && state !== 'stopped';
  }

  function showFolders(items, texts) {
    const name = (path) => (path === '' ? texts.topLevel : path);
    folder.replaceChildren(
      ...items.map((item, index) => {
        let text = texts.other;
        if (item.kind === 'folder') text = name(item.folder);
        if (item.kind === 'automatic') text = item.folder === null ? texts.automatic : fill(texts.automaticFound, { folder: name(item.folder) });
        return new Option(text, String(index), false, item.checked);
      }),
    );
  }

  // the boxes' rectangles in the page's viewport; a side's box that isn't drawn has none
  function rectangles() {
    return Object.fromEntries(
      SIDES.map((side) => {
        if (sides[side].node.hidden) return [side, null];
        const { x, y, width, height } = sides[side].box.getBoundingClientRect();
        return [side, { x, y, width, height }];
      }),
    );
  }

  // sends the frames when they changed, or always when `again`; a closed view sends none once
  function report(again = false) {
    if (shown === null) {
      if (reported !== CLOSED) onFrames(framesRequest({ sides: null, width: lastWidth }));
      reported = CLOSED;
      return;
    }
    lastWidth = shown.width;
    const live = shown.state === 'shown';
    const covered = document.querySelector(':popover-open, dialog[open]') !== null;
    const params = live ? framesRequest({ ...shown, boxes: rectangles(), covered }) : framesRequest({ sides: null, width: lastWidth });
    const key = JSON.stringify(params);
    if (!again && key === reported) return;
    reported = key;
    onFrames(params);
  }

  return {
    /** Shows a state, `none`, `loading`, `noSite`, `error` with a `message`, or `shown` with the site, its margin's `comments` or null, and pin mode. */
    show(view) {
      shown = view;
      render();
    },
    /** Shows a side's state from a preview event for the URL it was last asked to load. */
    setSideState(side, { state, message: text }) {
      if (sideStates[side] === null) return;
      sideStates[side] = { ...sideStates[side], state, message: text };
      if (shown?.state === 'shown') showStatus(sides[side], sideStates[side], shown.words.site);
    },
    /** Closes the view, reporting no frames. */
    hide() {
      shown = null;
      drawn = null;
      margin.replaceChildren();
      for (const side of SIDES) sideStates[side] = null;
      report();
    },
    /** Scrolls the margin to a comment's card. */
    revealComment(key) {
      margin.querySelector(`[data-comment="${key}"]`)?.scrollIntoView({ block: 'nearest' });
    },
    /** Sends the frames again, as they are. */
    report() {
      if (shown !== null) report(true);
    },
  };
}

function messageText({ state, phase, message, chosen, words }) {
  const texts = words.site;
  if (state === 'none') return texts.none;
  if (state === 'loading') return phase === 'pages' ? texts.readingPages : texts.readingRoot;
  if (state === 'error') return message;
  let looked = texts.looked;
  if (chosen === '') looked = texts.lookedTop;
  else if (chosen !== null) looked = fill(texts.lookedChosen, { folder: chosen });
  return `${texts.noSite}\n${looked}`;
}

function pickerText({ label, reason }, texts) {
  const page = label.startsWith('/') ? texts.home + label.slice(1) : label;
  return reason === null ? page : `${page} · ${texts[reason]}`;
}

// a group of buttons of which one is pressed; a click on another reports its value
function segmented(values, onPick) {
  const node = element('div', 'site-segmented');
  node.setAttribute('role', 'group');
  let pressed = null;
  const buttons = values.map((value) => {
    const button = element('button');
    button.dataset.value = value;
    button.addEventListener('click', () => {
      if (value !== pressed) onPick(value);
    });
    return button;
  });
  node.append(...buttons);
  return {
    node,
    buttons,
    show(value, texts, label) {
      pressed = value;
      node.setAttribute('aria-label', label);
      for (const button of buttons) {
        button.textContent = texts[button.dataset.value];
        button.setAttribute('aria-pressed', String(button.dataset.value === value));
      }
    },
  };
}

function element(tag, className, text) {
  const node = document.createElement(tag);
  if (className) node.className = className;
  if (text !== undefined) node.textContent = text;
  return node;
}
