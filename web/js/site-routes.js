/** The pages whose address their file names give, in the projects of the frameworks Heres knows. */

/** @typedef {import('./parse.js').Change} Change */
/** @typedef {import('./site-preview.js').Page} Page */
/** @typedef {import('./site-source.js').Framework} Framework */
/** @typedef {{ segments: string[], main: boolean }} Route   main: whether the file is the page's own, not its data's */

const GROUP = /^\(.*\)$/;
const NEXT_PAGE = /^page\.(?:jsx?|tsx?|mdx?)$/;
const NEXT_FILE = /\.(?:jsx?|tsx?|mdx?)$/;
// @slot, _private and (.) intercepting folders
const NEXT_UNLISTED = /^(?:@|_|\(\.)/;
const NEXT_SPECIAL = new Set(['api', '_app', '_document', '_error', '404', '500']);
const SVELTE_PAGE = /^\+page\.(?:(svelte|md)|(?:server\.)?[jt]s)$/;

// each framework's kinds of page: the folders they are in, and a file's route from its path's segments in one, null for no page
const ROUTES = {
  next: [
    { folders: ['app', 'src/app'], route: nextAppRoute },
    { folders: ['pages', 'src/pages'], route: nextPagesRoute },
  ],
  nuxt: [{ folders: ['pages', 'app/pages'], route: (path) => withoutGroups(fileRoute(path, /\.vue$/)) }],
  astro: [{ folders: ['src/pages'], route: astroRoute }],
  sveltekit: [{ folders: ['src/routes'], route: svelteRoute }],
};

/** The folders a framework's page files are in, for a project's folder; none for no known framework. */
export function pageFolders(folder, framework) {
  if (framework === null) return [];
  return ROUTES[framework].flatMap(({ folders }) => folders.map((name) => inProject(folder, name)));
}

/** The changed pages whose address their file names give, in the picker's order; `folder` is the project's, '' for the top level. */
export function routePages(changes, folder, framework) {
  const pages = new Map();
  for (const change of changes) {
    const route = pageRoute(change.path, folder, framework);
    if (route === null) continue;
    pages.set(route.address, [...(pages.get(route.address) ?? []), { ...change, main: route.main }]);
  }
  // '/' sorts before every other address
  return [...pages].sort(([a], [b]) => (a < b ? -1 : 1)).map(([address, files]) => page(address, files));
}

/** The addresses the file names of a site's pages give, sorted, '/' first. */
export function routeAddresses(paths, folder, framework) {
  const routes = paths.map((path) => pageRoute(path, folder, framework));
  return [...new Set(routes.filter((route) => route?.main).map(({ address }) => address))].sort();
}

// the address a page's file gives and whether it is the page's own, null for no page and for one with a parameter
function pageRoute(path, folder, framework) {
  const route = framework === null ? null : routeOf(path, folder, ROUTES[framework]);
  if (route === null || route.segments.some((segment) => segment.includes('['))) return null;
  return { address: `/${route.segments.map(encodeURIComponent).join('/')}`, main: route.main };
}

function routeOf(path, folder, kinds) {
  for (const { folders, route } of kinds) {
    for (const name of folders) {
      const prefix = `${inProject(folder, name)}/`;
      if (path.startsWith(prefix)) return route(path.slice(prefix.length).split('/'));
    }
  }
  return null;
}

function inProject(folder, name) {
  return folder === '' ? name : `${folder}/${name}`;
}

function nextAppRoute(path) {
  const folders = path.slice(0, -1);
  if (!NEXT_PAGE.test(path.at(-1)) || folders.some((name) => NEXT_UNLISTED.test(name))) return null;
  return withoutGroups({ segments: folders, main: true });
}

function nextPagesRoute(path) {
  const route = fileRoute(path, NEXT_FILE);
  return route === null || NEXT_SPECIAL.has(route.segments[0]) ? null : route;
}

function astroRoute(path) {
  return path.some((name) => name.startsWith('_')) ? null : fileRoute(path, /\.(?:astro|mdx?|html)$/);
}

function svelteRoute(path) {
  const file = SVELTE_PAGE.exec(path.at(-1));
  return file === null ? null : withoutGroups({ segments: path.slice(0, -1), main: file[1] !== undefined });
}

// the route of a file named after its page, index being its folder's
function fileRoute(path, extension) {
  const file = path.at(-1);
  if (!extension.test(file)) return null;
  const name = file.replace(extension, '');
  return { segments: name === 'index' ? path.slice(0, -1) : [...path.slice(0, -1), name], main: true };
}

function withoutGroups(route) {
  return route && { ...route, segments: route.segments.filter((segment) => !GROUP.test(segment)) };
}

// the entry of a page's changed files, by its own file when that changed, the one it has now before a removed one
function page(address, files) {
  const own = files.filter((file) => file.main);
  const { path } = own.find((file) => file.status !== 'D') ?? own[0] ?? files[0];
  const all = (status) => own.length > 0 && own.every((file) => file.status === status);
  let reason = 'changed';
  if (all('A')) reason = 'new';
  if (all('D')) reason = 'removed';
  return { path, address, reason };
}
