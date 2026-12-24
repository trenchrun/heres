/** The pictures of a server site's versions: which pages to take, and what the Website view shows of those kept. */

/** @typedef {{ address: string, takenAt: number, cut: number[] }} Picture   takenAt: Unix time in s; cut: the widths whose picture ends early */
/** @typedef {import('./site-preview.js').Side} Side */
/** @typedef {{ pictures: string }} PictureSide   pictures: the hash of the version whose pictures show */
/** @typedef {{ state: 'live'|'pictures', sides: { before: PictureSide|null, after: Side|PictureSide } } | { state: 'none', sides: null }} Shown */
/** @typedef {{ path: string|null, address: string, reason: import('./site-preview.js').Reason|null }} PicturedPage   null: unchanged */

// the most pictures a version has, and the most viewed addresses remembered
const PAGES_LIMIT = 10;
const VIEWED_LIMIT = 10;

/** Reads a `sitePictures` reply; throws naming what was expected. */
export function parsePictures(reply) {
  const pictures = reply?.pictures;
  if (!Array.isArray(pictures)) throw malformed('parsePictures', 'a list of pictures', pictures);
  return pictures.map((picture) => {
    const { address, takenAt, cut } = picture ?? {};
    if (!isAddress(address)) throw malformed('parsePictures', 'an address starting with "/"', address);
    if (!Number.isFinite(takenAt)) throw malformed('parsePictures', 'a takenAt in seconds', takenAt);
    if (!Array.isArray(cut) || !cut.every(Number.isInteger)) throw malformed('parsePictures', 'a cut that lists widths', cut);
    return { address, takenAt, cut };
  });
}

/** Reads a `siteFiles` reply into paths; throws naming what was expected. */
export function parseFiles(reply) {
  const files = reply?.files;
  if (typeof files !== 'string' || (files !== '' && !files.endsWith('\0'))) throw malformed('parseFiles', 'files output ending in a NUL', files);
  return files.split('\0').slice(0, -1);
}

/** The addresses to take of a version, changed ones first: at most 10 with the `pictures` it has, without those `tried`. */
export function wantedPages({ changed, viewed, all, pictures, tried }) {
  const changedFirst = new Set(changed.map(pageKey));
  const skipped = new Set([...pictures.map(({ address }) => address), ...tried].map(pageKey));
  const chosen = new Map();
  for (const address of ['/', ...changed, ...addressList(viewed), ...all]) {
    const key = pageKey(address);
    if (!skipped.has(key) && !chosen.has(key)) chosen.set(key, withoutFragment(address));
  }
  const wanted = [...chosen].slice(0, Math.max(PAGES_LIMIT - pictures.length, 0));
  const isChanged = ([key]) => changedFirst.has(key);
  return [...wanted.filter(isChanged), ...wanted.filter((page) => !isChanged(page))].map(([, address]) => address);
}

/** The last 10 addresses viewed, with one added first, without its fragment. */
export function viewedPages(stored, address) {
  return [...new Set([address, ...addressList(stored)].map(withoutFragment))].slice(0, VIEWED_LIMIT);
}

/** What a server site's sides show, from whether it can show live and each version's pictures; `sides.after` is the server's side when live. */
export function pictureSides({ live, sides, before, after }) {
  const earlier = sides.before === null || before.length === 0 ? null : { pictures: sides.before.hash };
  if (live) return { state: 'live', sides: { before: earlier, after: sides.after } };
  if (after.length > 0) return { state: 'pictures', sides: { before: earlier, after: { pictures: sides.after.hash } } };
  return { state: 'none', sides: null };
}

/** The picker's pages: the changed ones, then the others with a picture on either side, '/' first. */
export function picturedPages(pages, before, after) {
  const changed = new Set(pages.map(({ address }) => pageKey(address)));
  const others = new Map();
  for (const { address } of [...before, ...after]) {
    const key = pageKey(address);
    if (!changed.has(key) && !others.has(key)) others.set(key, address);
  }
  return [...pages, ...[...others.values()].sort().map((address) => ({ path: null, address, reason: null }))];
}

/** A version's picture of the page at an address, and why it has none when taking it failed; `failures` are the messages by address. */
export function pictureAt(address, pictures, failures) {
  const key = pageKey(address);
  const picture = pictures.find((candidate) => pageKey(candidate.address) === key) ?? null;
  const failed = picture === null ? [...failures].find(([page]) => pageKey(page) === key) : undefined;
  return { picture, failure: failed?.[1] ?? null };
}

/** What two addresses of one page share: a server may add or drop the slash that ends a path. */
export function pageKey(address) {
  const [path, ...query] = withoutFragment(address).split('?');
  return [path.length > 1 && path.endsWith('/') ? path.slice(0, -1) : path, ...query].join('?');
}

// a stored list of addresses, with anything else as an empty one
function addressList(value) {
  return Array.isArray(value) && value.every(isAddress) ? value : [];
}

function isAddress(value) {
  return typeof value === 'string' && value.startsWith('/');
}

function withoutFragment(address) {
  return address.split('#', 1)[0];
}

function malformed(parser, expected, value) {
  return new Error(`${parser}: expected ${expected}, got ${JSON.stringify(value)}`);
}
