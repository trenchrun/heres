/** The Website view: its bar of page, layout, comment, server and folder controls, a box per side, the margin, and the rows of the site's servers. */

import { formatDate } from './format.js';
import { agentMessage, asksAgent, outputEdit, rowKey } from './server-rows.js';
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
const GAP = 4;
const MARGIN = 8;
const SERVERS_WIDTH = 460;

/** Draws the Website view in `root` and reports its frames as they change, none once closed; the callbacks run from its controls. */
export function createSiteView(root, handlers) {
  const { onFrames, onAddress, onCommand, onWidth, onLayout, onShownSide, onPin, onComment, onFolder, onShowNow, onClose } = handlers;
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
  const serversButton = element('button', 'site-servers-button');
  const servers = serverList(handlers);
  const serversPopover = element('div', 'site-servers-popover');
  const folder = element('select', 'site-folder');
  const close = element('button', 'site-close', '×');
  const chrome = element('div', 'site-chrome');
  chrome.append(picker, address, navigation, widths.node, layouts.node, shownSides.node, pin, comment, showNowInstead, serversButton, folder, close);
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
  // tells a screen reader of a server's change, wherever its row shows
  const announcer = element('div', 'site-announcer');
  announcer.setAttribute('role', 'status');
  // each row's last announced status, null until the first rows
  let announced = null;
  root.classList.add('site-view');
  root.replaceChildren(chrome, hint, message, missing.node, past, boxes, serversPopover, announcer);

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
  for (const button of [...commands, pin, comment, close, showNow, showNowInstead, ...widths.buttons, ...layouts.buttons, ...shownSides.buttons]) {
    keepFocus(button);
  }

  serversPopover.popover = 'auto';
  serversPopover.tabIndex = -1;
  serversPopover.append(servers.node);
  serversButton.popoverTargetElement = serversPopover;
  serversPopover.addEventListener('beforetoggle', (event) => {
    if (event.newState !== 'open') return;
    const anchor = serversButton.getBoundingClientRect();
    const width = Math.min(SERVERS_WIDTH, window.innerWidth - 2 * MARGIN);
    const left = Math.max(MARGIN, Math.min(anchor.left, window.innerWidth - MARGIN - width));
    const top = anchor.bottom + GAP;
    Object.assign(serversPopover.style, { top: `${top}px`, left: `${left}px`, width: `${width}px`, maxHeight: `${window.innerHeight - top - MARGIN}px` });
  });
  // the popover takes the focus for its keys; focus left in it returns to the button, and a click outside on a control keeps its focus
  serversPopover.addEventListener('toggle', (event) => {
    if (event.newState === 'open') {
      serversPopover.focus();
      servers.followOutput();
    } else if (document.activeElement === null || document.activeElement === document.body || serversPopover.contains(document.activeElement)) {
      serversButton.focus();
    }
  });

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

  // the state without a running server: the servers' rows, launch.json's problem, and the sentence to copy for the agent when none can start
  function missingServer() {
    const node = element('div', 'pane-message with-action site-missing');
    const title = element('div', 'site-missing-title');
    const list = serverList(handlers);
    const problem = element('div', 'site-problem');
    const ask = element('div', 'site-ask');
    const label = element('span');
    const sentence = element('q');
    const copy = copyControl(handlers.onCopy, () => sentence.textContent);
    const pictures = element('div');
    ask.append(label, sentence, copy.button, copy.status);
    node.append(title, list.node, problem, ask, pictures);
    return {
      node,
      list,
      show(on) {
        node.hidden = !on;
        if (!on) {
          copy.clear();
          return;
        }
        const texts = shown.words.site;
        list.show(shown);
        setText(title, texts.noServer);
        setText(problem, shown.problem ?? '');
        problem.hidden = shown.problem === null;
        ask.hidden = !asksAgent(shown.rows);
        setText(label, texts.askAgent);
        setText(sentence, shown.startsServers ? texts.startAndListServer : texts.startServer);
        copy.show(texts.copy, texts);
        setText(pictures, picturesText(shown));
      },
    };
  }

  // the rows in the view without a server, else in the popover of the bar's button; the focus follows a row from one to the other
  function showServers(texts) {
    const inView = shown.state === 'noServer';
    const [from, to] = inView ? [servers, missing.list] : [missing.list, servers];
    const focused = from.focusedRow();
    missing.show(inView);
    serversButton.hidden = inView || !shown.offersServers;
    setText(serversButton, texts.servers);
    serversButton.title = texts.serversTitle;
    serversPopover.setAttribute('aria-label', texts.servers);
    if (serversButton.hidden) closeServers();
    else servers.show(shown);
    if (focused !== null && inView) to.focusRow(focused);
    else if (focused !== null && !serversButton.hidden) serversButton.focus();
    announce(texts);
  }

  function closeServers() {
    if (serversPopover.matches(':popover-open')) serversPopover.hidePopover();
  }

  function announce(texts) {
    const before = announced;
    announced = new Map(shown.rows.map((row) => [rowKey(row.server), serverStatus(row, shown.serverRefusals, texts)]));
    if (before === null) return;
    const changed = [...announced].filter(([key, text]) => before.has(key) && before.get(key) !== text).map(([, text]) => text);
    if (changed.length > 0) announcer.textContent = changed.join('. ');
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
    showServers(texts);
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
    /** Shows the servers' rows and a state: `none`, `loading`, `findingServer`, `noServer`, `notLive`, `noSite`, `error` with a `message`, or `shown`. */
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
      closeServers();
      shown = null;
      drawn = null;
      announced = null;
      announcer.textContent = '';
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

// what a row's server does, or why it isn't started or stopped
function serverStatus({ state, server }, refusals, texts) {
  const name = server.name ?? new URL(server.origin).host;
  const said = (text) => fill(texts.serverStatus, { server: name, text });
  const refusal = refusals.get(rowKey(server));
  if (refusal !== undefined) return said(refusal.message);
  if (state === 'failed') return said(server.run.reason);
  if (state === 'starting') return said(texts.serverStarting);
  if (state === 'running') return said(runningText(server, texts));
  return fill(texts.serverNotRunning, { server: name });
}

function runningText({ run }, texts) {
  return run === null ? texts.serverRunningOutside : texts.serverRunning;
}

// the servers' rows, which stay the same nodes while their servers change, so that their focus, selections, scrolling and open outputs stay
function serverList(handlers) {
  const node = element('ul', 'site-servers');
  const drawn = new Map();
  return {
    node,
    show({ rows, serverBusy, serverRefusals, words }) {
      const keys = rows.map(({ server }) => rowKey(server));
      // two entries without a command can have the same name
      const ids = keys.map((key, index) => (keys.indexOf(key) === index ? key : `${key} ${index}`));
      for (const [id, row] of drawn) {
        if (ids.includes(id)) continue;
        row.node.remove();
        drawn.delete(id);
      }
      rows.forEach((row, index) => {
        const id = ids[index];
        if (!drawn.has(id)) drawn.set(id, serverRow(handlers));
        const item = drawn.get(id);
        if (node.children[index] !== item.node) node.insertBefore(item.node, node.children[index] ?? null);
        item.show(row, { busy: serverBusy.has(keys[index]), refusal: serverRefusals.get(keys[index]) ?? null, words });
      });
      node.hidden = rows.length === 0;
    },
    /** The key of the row the focus is in, null for none. */
    focusedRow() {
      return [...drawn].find(([, row]) => row.node.contains(document.activeElement))?.[0] ?? null;
    },
    focusRow(id) {
      drawn.get(id)?.focus();
    },
    followOutput() {
      for (const row of drawn.values()) row.followOutput();
    },
  };
}

// a server's row: why it can't be used, or its name, command, status and output, with its one button and the one that copies a failure
function serverRow({ onStartServer, onStopServer, onCopy }) {
  const node = element('li', 'site-server');
  node.tabIndex = -1;
  const blocked = element('div');
  const head = element('div', 'site-server-head');
  const facts = element('div', 'site-server-facts');
  const name = element('span', 'site-server-name');
  const status = element('span', 'site-server-status');
  const started = element('div', 'site-server-start');
  const command = element('span', 'site-server-command');
  const folder = element('span');
  const action = element('button', 'site-server-action');
  const problem = element('div', 'site-server-problem');
  const place = element('div', 'site-server-place');
  const output = outputBox();
  const copying = element('div', 'site-server-copy');
  const copy = copyControl(onCopy, () => agentMessage(current.row, current.refusal, current.words));
  let current = null;
  started.append(command, ' ', folder);
  facts.append(name, status, started);
  head.append(facts, action);
  copying.append(copy.button, copy.status);
  node.append(blocked, head, problem, place, output.node, copying);
  keepFocus(action);
  action.addEventListener('click', () => {
    const { row, busy } = current;
    if (busy) return;
    if (row.action === 'start') onStartServer(row.server);
    else onStopServer(row.server.run.id);
  });

  return {
    node,
    show(row, { busy, refusal, words }) {
      const texts = words.site;
      const { state, server } = row;
      const failedNow = state === 'failed' && current?.row.state !== 'failed';
      current = { row, busy, refusal, words };
      const used = state !== 'blocked';
      node.dataset.state = state;
      blocked.hidden = used;
      head.hidden = !used;
      setText(blocked, used ? '' : serverLine(server, texts));
      setText(name, state === 'running' ? serverLabel(server, texts) : (server.name ?? new URL(server.origin).host));
      setText(status, { starting: texts.serverStarting, running: runningText(server, texts) }[state] ?? '');
      started.hidden = server.launch === null;
      setText(command, server.launch?.command ?? '');
      setText(folder, server.launch?.folder ? fill(texts.serverFolder, { folder: server.launch.folder }) : '');
      const reason = refusal?.message ?? (state === 'failed' ? server.run.reason : null);
      problem.hidden = reason === null;
      setText(problem, reason ?? '');
      // the port of a server that can start may be another folder's
      place.hidden = state !== 'startable' || server.state === 'notRunning';
      setText(place, place.hidden ? '' : serverLine(server, texts));
      output.show(row.output, texts);
      if (failedNow) output.open();
      copying.hidden = agentMessage(row, refusal, words) === null;
      if (copying.hidden) copy.clear();
      copy.show(texts.copyForAgent, texts);
      if (row.action === null && document.activeElement === action) node.focus();
      action.hidden = row.action === null;
      if (row.action !== null) setText(action, row.action === 'stop' ? texts.stopServer : state === 'failed' ? texts.startAgain : texts.startPreview);
      // still in tab order, unlike a disabled button, so the focus stays on it
      action.setAttribute('aria-disabled', String(busy));
    },
    focus() {
      (action.hidden ? node : action).focus();
    },
    followOutput: output.follow,
  };
}

// a server's output behind a disclosure: at its end when it opens, and following it until the user scrolls away
function outputBox() {
  const node = element('details', 'site-server-output');
  const summary = element('summary');
  const box = element('pre');
  const content = new Text('');
  let follows = true;
  box.tabIndex = 0;
  box.append(content);
  node.append(summary, box);
  node.addEventListener('toggle', () => {
    if (!node.open) return;
    follows = true;
    follow();
  });
  box.addEventListener('scroll', () => {
    if (box.clientHeight > 0) follows = box.scrollHeight - box.scrollTop - box.clientHeight < 2;
  });

  function follow() {
    if (follows) box.scrollTop = box.scrollHeight;
  }

  return {
    node,
    follow,
    open() {
      node.open = true;
    },
    /** Shows the output, null or empty for none yet, editing the text so that a selection in what stays is kept. */
    show(output, texts) {
      node.hidden = output === null || output === '';
      setText(summary, texts.serverOutput);
      box.setAttribute('aria-label', texts.serverOutput);
      const next = output ?? '';
      if (next === content.data) return;
      const { drop, keep, insert } = outputEdit(content.data, next);
      if (drop > 0) {
        const { scrollTop, scrollHeight } = box;
        content.deleteData(0, drop);
        box.scrollTop = scrollTop - (scrollHeight - box.scrollHeight);
      }
      content.replaceData(keep, content.length - keep, insert);
      follow();
    },
  };
}

// a button that copies `text()`, and the status that says so
function copyControl(onCopy, text) {
  const button = element('button');
  const status = element('span', 'site-copy-status');
  status.setAttribute('role', 'status');
  let texts = null;
  keepFocus(button);
  button.addEventListener('click', async () => {
    try {
      await onCopy(text());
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
  return {
    button,
    status,
    show(label, words) {
      texts = words;
      setText(button, label);
    },
    clear() {
      status.textContent = '';
    },
  };
}

// a click leaves the focus where it is, such as in the log
function keepFocus(button) {
  button.addEventListener('mousedown', (event) => event.preventDefault());
}

// writing the same text again would drop a selection in it
function setText(node, text) {
  if (node.textContent !== text) node.textContent = text;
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
