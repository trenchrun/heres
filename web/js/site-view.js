/** The Website view: the picker of affected pages, the address, navigation, width, layout, comment and folder controls, a box per side, and the margin. */

import { formatDate } from './format.js';
import { SITE_WIDTHS, framesRequest, isPicture, pickerEntries, previewURL } from './site-preview.js';
import { offersPin } from './site-comments.js';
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
const COPIED_MS = 1500;

/** Draws the Website view in `root` and reports its frames as they change, none once closed; the callbacks run from its controls. */
export function createSiteView(root, handlers) {
  const { onFrames, onAddress, onCommand, onWidth, onLayout, onShownSide, onPin, onComment, onFolder, onCopy, onShowNow, onClose } = handlers;
  let shown = null;
  let reported = CLOSED;
  let lastWidth = 'desktop';
  // what the margin last drew, which it draws again only when one of them changes
  let drawn = null;
  // the folder menu's items last drawn, since drawing them again closes the open menu
  let drawnFolders = null;
  // the picker's entries last drawn, for the same reason
  let drawnPages = null;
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
  const showNowInstead = element('button', 'site-show-now');
  const folder = element('select', 'site-folder');
  const close = element('button', 'site-close', '×');
  const chrome = element('div', 'site-chrome');
  chrome.append(picker, address, navigation, widths.node, layouts.node, shownSides.node, pin, comment, showNowInstead, folder, close);
  const hint = element('div', 'site-hint');
  const sides = Object.fromEntries(SIDES.map((side) => [side, sideNode(side)]));
  const margin = element('div', 'site-margin');
  const boxes = element('div', 'site-sides');
  boxes.append(sides.before.node, sides.after.node, margin);
  const missing = missingServer();
  const past = element('div', 'pane-message with-action');
  const pastText = element('div');
  const pastPictures = element('div');
  const showNow = element('button');
  past.append(pastText, pastPictures, showNow);
  root.classList.add('site-view');
  root.replaceChildren(chrome, hint, message, missing.node, past, boxes);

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
  for (const button of [showNow, showNowInstead]) button.addEventListener('click', onShowNow);
  // the buttons take no focus, so the log keeps it
  for (const button of [...commands, pin, comment, close, showNow, showNowInstead, missing.copy, ...widths.buttons, ...layouts.buttons, ...shownSides.buttons]) {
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
    const name = element('span');
    const server = element('span', 'site-side-server');
    const picture = element('span', 'site-side-picture');
    const taken = element('span', 'site-side-taken');
    label.append(name, server, picture, taken);
    const box = element('div', 'site-box');
    const url = element('div', 'site-box-url');
    const width = element('div', 'site-box-width');
    const status = element('div', 'site-box-status');
    const reload = element('button', 'site-box-reload');
    reload.addEventListener('click', () => onCommand('reload'));
    box.append(url, width, status, reload);
    node.append(label, box);
    return { node, name, server, picture, taken, box, url, width, status, reload };
  }

  // the state without a running server: the servers launch.json names, its problem, and the sentence to copy for the agent
  function missingServer() {
    const node = element('div', 'pane-message with-action site-missing');
    const title = element('div', 'site-missing-title');
    const lines = element('ul', 'site-servers');
    const problem = element('div', 'site-problem');
    const ask = element('div', 'site-ask');
    const label = element('span');
    const sentence = element('q');
    const copy = element('button');
    const status = element('span', 'site-copy-status');
    status.setAttribute('role', 'status');
    const pictures = element('div');
    // drawing the same texts again would drop a selection in them
    let shownKey = null;
    copy.addEventListener('click', async () => {
      const texts = shown.words.site;
      try {
        await onCopy(texts.startServer);
        status.classList.remove('error');
        status.textContent = texts.copied;
        setTimeout(() => {
          if (status.textContent === texts.copied) status.textContent = '';
        }, COPIED_MS);
      } catch (error) {
        status.classList.add('error');
        status.textContent = fill(texts.copyFailed, { error: error.message });
      }
    });
    ask.append(label, sentence, copy, status);
    node.append(title, lines, problem, ask, pictures);
    return {
      node,
      copy,
      show(on) {
        node.hidden = !on;
        if (!on) {
          status.textContent = '';
          return;
        }
        const texts = shown.words.site;
        const key = JSON.stringify([shown.servers, shown.problem, shown.takesPictures, texts]);
        if (key === shownKey) return;
        shownKey = key;
        title.textContent = texts.noServer;
        lines.replaceChildren(...shown.servers.map((server) => element('li', '', serverLine(server, texts))));
        lines.hidden = shown.servers.length === 0;
        problem.textContent = shown.problem ?? '';
        problem.hidden = shown.problem === null;
        label.textContent = texts.askAgent;
        sentence.textContent = texts.startServer;
        copy.textContent = texts.copy;
        pictures.textContent = picturesText(shown);
      },
    };
  }

  function render() {
    const { state, words } = shown;
    const texts = words.site;
    root.setAttribute('aria-label', texts.view);
    const live = state === 'shown';
    const text = live ? null : messageText(shown);
    message.hidden = text === null;
    message.classList.toggle('error', state === 'error');
    message.textContent = text ?? '';
    missing.show(state === 'noServer');
    past.hidden = state !== 'notLive';
    pastText.textContent = texts.notLive;
    pastPictures.textContent = picturesText(shown);
    showNow.textContent = showNowInstead.textContent = texts.showNow;
    showNowInstead.hidden = !live || !shown.offersNow;
    for (const node of [picker, address, navigation, widths.node]) node.hidden = !live;
    layouts.node.hidden = !live || (shown.server !== null && shown.sides.before === null);
    boxes.hidden = !live;
    for (const button of commands) button.title = texts[button.dataset.command];
    for (const button of commands) button.setAttribute('aria-label', button.title);
    for (const button of commands) button.disabled = button.dataset.command === 'reload' && live && isPicture(shown.sides.after);
    close.title = texts.close;
    close.setAttribute('aria-label', texts.close);
    picker.setAttribute('aria-label', texts.page);
    address.setAttribute('aria-label', texts.address);
    folder.setAttribute('aria-label', texts.folder);
    folder.hidden = shown.folders.length === 0;
    if (!folder.hidden) showFolders(shown.folders, texts);
    widths.show(shown.width, texts, texts.width);
    layouts.show(shown.layout, texts, texts.layout);
    const single = live && shown.layout === 'single' && shown.sides.before !== null;
    shownSides.node.hidden = !single;
    shownSides.show(shown.shownSide, texts, texts.shownSide);
    showCommenting(live && shown.canComment, texts);
    if (live) showPages();
    else for (const side of SIDES) sideStates[side] = null;
    showMargin(live ? shown.comments : null, single);
    report();
  }

  function showCommenting(on, texts) {
    const pins = on && offersPin(shown.sides);
    comment.hidden = !on;
    pin.hidden = !pins;
    hint.hidden = !pins || !shown.pinMode;
    Object.assign(pin, { textContent: texts.pin, title: texts.pinTitle });
    pin.setAttribute('aria-pressed', String(pins && shown.pinMode));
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
    showPicker(pickerEntries(pages, current, folderPath), texts);
    address.textContent = current;
    address.title = shown.title === null ? current : `${shown.title}\n${current}`;
    const single = shown.layout === 'single' && versions.before !== null;
    for (const side of SIDES) {
      const node = sides[side];
      const version = versions[side];
      node.node.hidden = (single && shown.shownSide !== side) || (shown.server !== null && version === null);
      node.name.textContent = texts[side];
      node.server.textContent = version?.origin === undefined ? '' : serverLabel(shown.server, texts);
      showTaken(node, shown.pictures[side]?.picture ?? null, texts);
      if (version === null) {
        sideStates[side] = null;
        Object.assign(node.url, { textContent: shown.lacksEarlier ? texts.noPicturesBefore : texts.noBefore, title: '' });
        node.width.textContent = '';
        if (shown.lacksEarlier) showMissing(node, null);
        else showStatus(node, null, texts);
        continue;
      }
      const url = previewURL(version, folderPath, addresses[side], generation);
      if (sideStates[side]?.url !== url) sideStates[side] = { url, address: addresses[side], state: 'loading', message: null };
      if (isMissing(side)) {
        Object.assign(node.url, { textContent: texts.noPicture, title: url });
        node.width.textContent = '';
        showMissing(node, shown.pictures[side].failure);
        continue;
      }
      Object.assign(node.url, { textContent: url, title: url });
      node.width.textContent = fill(texts.boxWidth, { width: SITE_WIDTHS[shown.width] });
      showStatus(node, sideStates[side], texts);
    }
  }

  // whether a side shows a version's pictures and the version has none of the side's page
  function isMissing(side) {
    return shown.pictures?.[side]?.picture === null;
  }

  function showPicker(entries, texts) {
    const key = JSON.stringify(entries);
    if (drawnPages !== null && drawnPages.key === key && drawnPages.texts === texts) return;
    drawnPages = { key, texts };
    picker.replaceChildren(...entries.map((entry) => new Option(pickerText(entry, texts), entry.address, false, entry.current)));
  }

  function showTaken(node, picture, texts) {
    node.picture.hidden = node.taken.hidden = picture === null;
    if (picture === null) return;
    const cut = picture.cut.includes(SITE_WIDTHS[shown.width]);
    node.picture.textContent = texts.picture;
    node.taken.textContent = node.taken.title = [formatDate(picture.takenAt, Date.now()), ...(cut ? [texts.pictureCut] : [])].join(' · ');
  }

  function showMissing(node, failure) {
    node.box.dataset.state = 'missing';
    node.status.textContent = failure ?? '';
    node.status.hidden = failure === null;
    node.reload.hidden = true;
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
    const key = JSON.stringify(items);
    if (drawnFolders !== null && drawnFolders.key === key && drawnFolders.texts === texts) return;
    drawnFolders = { key, texts };
    folder.replaceChildren(...items.map((item, index) => new Option(folderText(item, texts), String(index), false, item.checked)));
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

  // sends the frames when they or the picked address changed, or always when `again`; a closed view sends none once
  function report(again = false) {
    if (shown === null) {
      if (reported !== CLOSED) onFrames(framesRequest({ sides: null, width: lastWidth }));
      reported = CLOSED;
      return;
    }
    lastWidth = shown.width;
    const live = shown.state === 'shown';
    const covered = document.querySelector(':popover-open, dialog[open]') !== null;
    const missing = SIDES.filter(isMissing);
    const params = live ? framesRequest({ ...shown, boxes: rectangles(), covered, missing }) : framesRequest({ sides: null, width: lastWidth });
    const key = JSON.stringify([params, shown.pick]);
    if (!again && key === reported) return;
    reported = key;
    onFrames(params);
  }

  return {
    /** Shows a state, `none`, `loading`, `findingServer`, `noServer`, `notLive`, `noSite`, `error` with a `message`, or `shown` with the site. */
    show(view) {
      shown = view;
      render();
    },
    /** Shows a side's state from a preview event for the URL it was last asked to load. */
    setSideState(side, { state, message: text }) {
      if (sideStates[side] === null) return;
      sideStates[side] = { ...sideStates[side], state, message: text };
      if (shown?.state === 'shown' && !isMissing(side)) showStatus(sides[side], sideStates[side], shown.words.site);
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

// when Heres takes pictures of a server's site, or where to have it take them
function picturesText({ takesPictures, words }) {
  return takesPictures ? words.site.picturesOn : words.site.picturesOff;
}

// the one text of a state, null for a state with controls of its own
function messageText({ state, phase, message, chosen, problem, words }) {
  const texts = words.site;
  if (state === 'noServer' || state === 'notLive') return null;
  if (state === 'none') return texts.none;
  if (state === 'loading') return { root: texts.readingRoot, pages: texts.readingPages, pictures: texts.readingPictures }[phase];
  if (state === 'findingServer') return texts.findingServer;
  if (state === 'error') return message;
  let looked = texts.looked;
  if (chosen === '') looked = texts.lookedTop;
  else if (chosen !== null) looked = fill(texts.lookedChosen, { folder: chosen });
  return [texts.noSite, looked, ...(problem === null ? [] : [problem])].join('\n');
}

function folderText(item, texts) {
  const name = (path) => (path === '' ? texts.topLevel : path);
  if (item.kind === 'other') return texts.other;
  if (item.kind === 'folder') return name(item.folder);
  if (item.kind === 'server') return serverLabel(item, texts);
  if (item.source === 'server') return fill(texts.automaticFound, { folder: texts.runningSite });
  return item.folder === null ? texts.automatic : fill(texts.automaticFound, { folder: name(item.folder) });
}

function serverLabel({ name, origin }, texts) {
  if (origin === null) return name;
  return name === null ? new URL(origin).host : fill(texts.serverLabel, { name, address: new URL(origin).host });
}

// why a server that launch.json names can't be used
function serverLine({ name, origin, state, place }, texts) {
  const address = new URL(origin).host;
  if (state === 'otherWorktree') return fill(texts.serverOtherWorktree, { address, place });
  if (state === 'elsewhere') return place === null ? fill(texts.serverElsewhereUnnamed, { address }) : fill(texts.serverElsewhere, { address, place });
  return fill(texts.serverNotRunning, { server: name === null ? address : fill(texts.serverNamed, { name, address }) });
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
