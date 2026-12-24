/** The website preview's model: each side's version, its URLs and page addresses, where the site is, and the pages a selection affects. */

import { sections } from './changes-scroll.js';
import { pageKey } from './site-pictures.js';
import { chosenRoot, offersServer, packagePath, serverKey } from './site-source.js';
import { fill } from './words.js';

export { chosenRoot };

/** @typedef {import('./parse.js').Change} Change */
/** @typedef {{ hash: string|null } | { origin: string } | { pictures: string }} Side
             null hash: the working tree; origin: a server's; pictures: the hash of the version whose pictures show */
/** @typedef {{ before: Side|null, after: Side }} Sides */
/** @typedef {'changed'|'new'|'removed'|'uses'} Reason */
/** @typedef {{ path: string, address: string, reason: Reason }} Page   path: the repository path; address: as the preview loads it */
/** @typedef {{ x: number, y: number, width: number, height: number }} Box   CSS px of the page's viewport */
/** @typedef {{ side: 'before'|'after', url: string, x: number, y: number, width: number, height: number, visible: boolean }} Frame */
/** @typedef {{ address: string, label: string, reason: Reason|null, current: boolean }} PickerEntry   label: '/' for the folder's index.html */
/** @typedef {import('./site-source.js').Choice} Choice */
/** @typedef {{ kind: 'automatic', folder: string|null, source: 'files'|'server'|'none', checked: boolean }
             | { kind: 'folder'|'other', folder: string|null, checked: boolean }
             | { kind: 'server', key: string, name: string|null, origin: string|null, checked: boolean }} FolderItem
             automatic's folder: the one detected; a chosen server that isn't found has no origin when only its name is known */

/** The folders Heres looks for a site in, in order, by their index.html; '' is the top level. */
export const SITE_FOLDERS = ['', 'docs', 'public', 'site'];

/** The site widths in CSS px, by preference value. */
export const SITE_WIDTHS = { desktop: 1280, phone: 390 };

const SCHEME = 'heres-site';
const PICTURE_SCHEME = 'heres-picture';
const INDEX = 'index.html';
const PAGE = /\.html?$/i;
// the most names a mentions request takes
const NAMES_LIMIT = 100;
const TREE_ENTRY = /^(\d{6}) (\S+) ([0-9a-f]{4,64}) (\d+|-)\t(.+)$/s;
const WORKING_ENTRY = /^(\d+)\t(.+)$/s;
const REGULAR_MODES = new Set(['100644', '100755']);
const encoder = new TextEncoder();

/** The sides of what's shown: a version against its parent, the uncommitted changes against their base, or a range. */
export function previewSides(shown) {
  const side = (hash) => (hash === null || hash === 'empty' ? null : { hash });
  switch (shown.view) {
    case 'commit':
      return { before: side(shown.parent), after: { hash: shown.commit } };
    case 'uncommitted':
      return { before: side(shown.base), after: { hash: null } };
    case 'range':
      return { before: side(shown.base), after: { hash: shown.head } };
    default:
      throw new Error(`previewSides: expected a view of commit, uncommitted or range, got ${JSON.stringify(shown.view)}`);
  }
}

/** Whether a side shows a version's pictures. */
export function isPicture(side) {
  return side.pictures !== undefined;
}

/** The host of a side's site in a folder, at a working-tree generation; the format GitCore's SiteLocation parses. */
export function siteHost(side, root, generation) {
  const version = side.hash ?? `w${generation}`;
  const folder = [...encoder.encode(root)].map((byte) => byte.toString(16).padStart(2, '0')).join('');
  return `${version}.r${folder}`;
}

/** The URL a side loads an address at; a server's side and a version's pictures take no folder or generation. */
export function previewURL(side, root, address, generation) {
  if (side.origin !== undefined) return side.origin + address;
  if (isPicture(side)) return `${PICTURE_SCHEME}://${side.pictures}${address.split('#', 1)[0]}`;
  return `${SCHEME}://${siteHost(side, root, generation)}${address}`;
}

/** The address of a repository path in a site's folder: its folder's `/` form for an index.html, segments percent-encoded; null outside the folder. */
export function pageAddress(path, root) {
  const inside = relativePath(path, root);
  if (inside === null) return null;
  const segments = inside.split('/');
  if (segments.at(-1) === INDEX) segments[segments.length - 1] = '';
  return `/${segments.map(encodeURIComponent).join('/')}`;
}

/** The repository path an address names in a folder, decoded, without query or fragment; null for one that can't be decoded. */
export function addressPath(address, root) {
  const [path] = address.split(/[?#]/, 1);
  if (!path.startsWith('/')) return null;
  let decoded;
  try {
    decoded = decodeURIComponent(path.slice(1));
  } catch {
    return null;
  }
  const inside = decoded === '' || decoded.endsWith('/') ? decoded + INDEX : decoded;
  return root === '' ? inside : `${root}/${inside}`;
}

/** The `entries` request's paths: each folder's index.html, the chosen folder's when it isn't among them, then the folders' package.json files. */
export function entriesPaths(chosen) {
  const folders = chosen === null || SITE_FOLDERS.includes(chosen) ? SITE_FOLDERS : [...SITE_FOLDERS, chosen];
  // a chosen folder shows from its files, whatever its package.json has, and the request takes 8 paths
  return [...folders.map(indexPath), ...new Set(SITE_FOLDERS.map(packagePath))];
}

/** Reads an `entries` reply, at a commit or in the working tree, into sizes by path; throws naming what was expected. */
export function parseEntries(reply) {
  const sizes = new Map();
  if (typeof reply.entries === 'string') {
    for (const record of nulRecords(reply.entries, 'parseEntries')) {
      const entry = TREE_ENTRY.exec(record);
      if (!entry) throw malformed('parseEntries', 'an entry "<mode> <type> <id> <size>\\t<path>"', record);
      const [, mode, type, , size, path] = entry;
      if (REGULAR_MODES.has(mode) && type === 'blob' && size !== '-') sizes.set(path, Number(size));
    }
  } else if (typeof reply.working === 'string') {
    for (const record of nulRecords(reply.working, 'parseEntries')) {
      const entry = WORKING_ENTRY.exec(record);
      if (!entry) throw malformed('parseEntries', 'a working entry "<size>\\t<path>"', record);
      sizes.set(entry[2], Number(entry[1]));
    }
  } else {
    throw malformed('parseEntries', 'an entries or working output', reply);
  }
  return sizes;
}

/** The site's folder: the chosen one, else the first of SITE_FOLDERS, when its index.html is a file; else null. */
export function detectRoot(sizes, chosen = null) {
  if (chosen !== null) return sizes.has(indexPath(chosen)) ? chosen : null;
  return SITE_FOLDERS.find((folder) => sizes.has(indexPath(folder))) ?? null;
}

/** The first `mentions` names: base names of the changed non-page files in the folder, sorted and deduplicated, at most 100. */
export function firstNames(changes, root) {
  return names(siteChanges(changes, root).flatMap((change) => [change.path, change.oldPath].filter((path) => path !== null)), []);
}

/** Reads a `mentions` reply into repository paths, dropping a commit's `<hash>:` prefix; throws naming what was expected. */
export function parseMentions(reply, hash) {
  const records = nulRecords(reply.files, 'parseMentions');
  if (hash === null) return records;
  const prefix = `${hash}:`;
  return records.map((record) => {
    if (!record.startsWith(prefix)) throw malformed('parseMentions', `${JSON.stringify(prefix)} before each path`, record);
    return record.slice(prefix.length);
  });
}

/** The second names: base names of the non-page files among the first call's, not searched yet, sorted. */
export function secondNames(files, first) {
  return names(files, first);
}

/** The pages a selection affects, in the picker's order. */
export function affectedPages(changes, root, { first, second }) {
  const isSitePage = (path) => isPage(path) && relativePath(path, root) !== null;
  const changed = changes.filter((change) => isSitePage(change.path)).map((change) => ({ path: change.path, reason: changeReason(change) }));
  const listed = new Set(changed.map((page) => page.path));
  const uses = [];
  for (const path of [...(first ?? []), ...(second ?? [])]) {
    if (!isSitePage(path) || listed.has(path)) continue;
    listed.add(path);
    uses.push({ path, reason: 'uses' });
  }
  return [...ordered(changed, root), ...ordered(uses, root)].map(({ path, reason }) => ({ path, address: pageAddress(path, root), reason }));
}

/** The address a selection opens at: of its changed pages, the first one with a picture in `pictures`, else the first. */
export function startAddress(pages, { current, lastViewed, pictures = [] }) {
  const pictured = new Set(pictures.map(({ address }) => pageKey(address)));
  if (pages.length > 0) return (pages.find(({ address }) => pictured.has(pageKey(address))) ?? pages[0]).address;
  if (current !== null) return current;
  return typeof lastViewed === 'string' && lastViewed.startsWith('/') ? lastViewed : '/';
}

/** A stored width, with unknown values as 'desktop'. */
export function previewWidth(value) {
  return Object.hasOwn(SITE_WIDTHS, value) ? value : 'desktop';
}

/** A stored layout, 'sideBySide' or 'single', with unknown values as 'sideBySide'. */
export function previewLayout(value) {
  return value === 'single' ? 'single' : 'sideBySide';
}

/** The `preview` request's params: the sides' frames and the width; `missing` names the sides without their page's picture, loaded but not visible. */
export function framesRequest({ sides, root, addresses, generation, layout, shownSide, boxes, covered, width, missing = [] }) {
  const siteWidth = SITE_WIDTHS[previewWidth(width)];
  if (sides === null || (root === null && sides.after.hash !== undefined)) return { frames: [], siteWidth };
  const single = previewLayout(layout) === 'single' && sides.before !== null;
  const shown = single ? shownSide : null;
  const names = sides.before === null ? ['after'] : ['before', 'after'];
  const frames = names.map((side) => {
    const box = boxes[shown ?? side];
    const empty = box == null || box.width <= 0 || box.height <= 0;
    const { x = 0, y = 0 } = box ?? {};
    return {
      side,
      url: previewURL(sides[side], root, addresses[side], generation),
      x,
      y,
      width: empty ? Math.max(box?.width ?? 0, 1) : box.width,
      height: empty ? Math.max(box?.height ?? 0, 1) : box.height,
      visible: !covered && !empty && !missing.includes(side) && (shown === null || shown === side),
    };
  });
  return { frames, siteWidth };
}

/** The picker's entries: the affected pages, and the current address first when it names none of them; a null root matches a server's by address. */
export function pickerEntries(pages, current, root) {
  const shown = current === null ? undefined : listedPage(pages, current, root);
  const entries = pages.map((page) => ({ address: page.address, label: addressLabel(page.address), reason: page.reason, current: page === shown }));
  if (current === null || entries.some((entry) => entry.current)) return entries;
  return [{ address: current, label: addressLabel(current), reason: null, current: true }, ...entries];
}

/** Whether a change's header offers Preview: an .html or .htm file, ignoring case, at its new path, or its old one when deleted. */
export function offersPreview(change) {
  return isPage(change.path);
}

/** The one scroll's Website line for the affected pages in the window's words, or null for none. */
export function scrollLine(pages, words) {
  if (pages.length === 0) return null;
  const label = addressLabel(pages[0].address);
  const page = label.startsWith('/') ? words.site.home + label.slice(1) : label;
  const others = pages.length - 1;
  return others === 0 ? fill(words.site.line, { page }) : fill(words.site.lineMore, { page, count: others });
}

/** The folder menu: Automatic with what it gives, the folders found, the servers that can be chosen, the chosen one of either, and Other Folder…. */
export function folderMenu(sizes, choice, { servers, source }) {
  const chosen = choice.kind === 'folder' ? choice.folder : null;
  const found = SITE_FOLDERS.filter((folder) => sizes.has(indexPath(folder)));
  const folders = chosen === null || found.includes(chosen) ? found : [...found, chosen];
  return [
    { kind: 'automatic', folder: detectRoot(sizes), source, checked: choice.kind === 'automatic' },
    ...folders.map((folder) => ({ kind: 'folder', folder, checked: folder === chosen })),
    ...serverItems(servers, choice.kind === 'server' ? choice.key : null),
    { kind: 'other', folder: null, checked: false },
  ];
}

// a chosen server that can't be used stays listed, so the menu shows the choice
function serverItems(servers, chosen) {
  const items = servers
    .filter((server) => offersServer(server) || serverKey(server) === chosen)
    .map((server) => ({ kind: 'server', key: serverKey(server), name: server.name, origin: server.origin }));
  if (chosen !== null && !items.some(({ key }) => key === chosen)) items.push(missingServer(chosen));
  return items.map((item) => ({ ...item, checked: item.key === chosen }));
}

function missingServer(key) {
  const value = key.slice(key.indexOf(':') + 1);
  const known = key.startsWith('name:') ? { name: value, origin: null } : { name: null, origin: `http://localhost:${value}` };
  return { kind: 'server', key, ...known };
}

// the listed page an address shows: a server's by its path and query, else by its path alone when the listed address has no query
function listedPage(pages, current, root) {
  if (root !== null) {
    const path = addressPath(current, root);
    return path === null ? undefined : pages.find((page) => page.path === path);
  }
  const query = (address) => address.split('#', 1)[0].split('?').slice(1).join('?');
  const samePath = pages.filter(({ address }) => servedPath(address) === servedPath(current));
  return samePath.find(({ address }) => query(address) === query(current)) ?? samePath.find(({ address }) => query(address) === '');
}

// an address's path decoded where it can be, without the trailing slash some servers add
function servedPath(address) {
  const [path] = address.split(/[?#]/, 1);
  const bare = path.length > 1 && path.endsWith('/') ? path.slice(0, -1) : path;
  try {
    return decodeURIComponent(bare);
  } catch {
    return bare;
  }
}

// an address as the picker shows it: its path decoded where it can be, without the leading slash, then its query and fragment
function addressLabel(address) {
  const at = address.search(/[?#]/);
  const [path, rest] = at === -1 ? [address, ''] : [address.slice(0, at), address.slice(at)];
  if (path === '/') return `/${rest}`;
  let decoded;
  try {
    decoded = decodeURIComponent(path);
  } catch {
    decoded = path;
  }
  return decoded.slice(1) + rest;
}

function indexPath(folder) {
  return folder === '' ? INDEX : `${folder}/${INDEX}`;
}

function relativePath(path, root) {
  if (root === '') return path;
  return path.startsWith(`${root}/`) ? path.slice(root.length + 1) : null;
}

function siteChanges(changes, root) {
  return changes.filter((change) => relativePath(change.path, root) !== null || (change.oldPath !== null && relativePath(change.oldPath, root) !== null));
}

function isPage(path) {
  return PAGE.test(path);
}

function changeReason(change) {
  if (change.status === 'A') return 'new';
  if (change.status === 'D') return 'removed';
  return 'changed';
}

function names(paths, excluded) {
  const skipped = new Set(excluded);
  const found = new Set(paths.map((path) => path.slice(path.lastIndexOf('/') + 1)).filter((name) => !isPage(name) && !skipped.has(name)));
  return [...found].sort().slice(0, NAMES_LIMIT);
}

function ordered(pages, root) {
  const reasons = new Map(pages.map((page) => [page.path, page.reason]));
  const index = indexPath(root);
  const paths = sections(pages.map((page) => ({ path: page.path, oldPath: null })), { showAll: true }).sections.map((section) => section.change.path);
  const sorted = reasons.has(index) ? [index, ...paths.filter((path) => path !== index)] : paths;
  return sorted.map((path) => ({ path, reason: reasons.get(path) }));
}

function nulRecords(text, parser) {
  if (text === '') return [];
  const records = text.split('\0');
  if (records.pop() !== '') throw malformed(parser, 'output ending in a NUL', text);
  return records;
}

function malformed(parser, expected, value) {
  return new Error(`${parser}: expected ${expected}, got ${JSON.stringify(value)}`);
}
