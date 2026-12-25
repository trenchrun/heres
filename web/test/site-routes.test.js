import { test } from 'node:test';
import assert from 'node:assert/strict';
import { pageFolders, routeAddresses, routePages } from '../js/site-routes.js';
import { parseChanges, parseLog, parseUncommitted } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const change = (path, status = 'M', oldPath = null) => ({ status, path, oldPath });
const summary = (pages) => pages.map(({ path, address, reason }) => [path, address, reason]);
const addressOf = (path, framework, folder = '') => routePages([change(path)], folder, framework)[0]?.address ?? null;

for (const [framework, path, address] of [
  ['next', 'app/page.tsx', '/'],
  ['next', 'app/pricing/page.js', '/pricing'],
  ['next', 'src/app/blog/first post/page.mdx', '/blog/first%20post'],
  ['next', 'app/(info)/about/page.tsx', '/about'],
  ['next', 'app/(home)/page.tsx', '/'],
  ['next', 'app/claims/[id]/page.tsx', null],
  ['next', 'app/docs/[[...slug]]/page.tsx', null],
  ['next', 'app/@modal/login/page.tsx', null],
  ['next', 'app/_drafts/plans/page.tsx', null],
  ['next', 'app/feed/(.)photo/page.tsx', null],
  ['next', 'app/feed/(..)(..)photo/page.tsx', null],
  ['next', 'app/pricing/layout.tsx', null],
  ['next', 'app/pricing/homepage.tsx', null],
  ['next', 'app/page.css', null],
  ['next', 'pages/index.tsx', '/'],
  ['next', 'pages/about.jsx', '/about'],
  ['next', 'src/pages/blog/index.mdx', '/blog'],
  ['next', 'pages/blog/[slug].tsx', null],
  ['next', 'pages/_app.tsx', null],
  ['next', 'pages/_document.tsx', null],
  ['next', 'pages/_error.js', null],
  ['next', 'pages/404.tsx', null],
  ['next', 'pages/500.tsx', null],
  ['next', 'pages/api/quote.ts', null],
  ['next', 'pages/help/api.tsx', '/help/api'],
  ['next', 'pages/about.css', null],
  ['next', 'components/page.tsx', null],
  ['nuxt', 'pages/index.vue', '/'],
  ['nuxt', 'app/pages/pets/cats.vue', '/pets/cats'],
  ['nuxt', 'pages/(marketing)/prices.vue', '/prices'],
  ['nuxt', 'pages/users-[group]/list.vue', null],
  ['nuxt', 'components/Header.vue', null],
  ['astro', 'src/pages/index.astro', '/'],
  ['astro', 'src/pages/blog/index.md', '/blog'],
  ['astro', 'src/pages/terms.html', '/terms'],
  ['astro', 'src/pages/café.mdx', '/caf%C3%A9'],
  ['astro', 'src/pages/_draft.astro', null],
  ['astro', 'src/pages/_parts/card.astro', null],
  ['astro', 'src/pages/[pet].astro', null],
  ['astro', 'src/pages/feed.xml.js', null],
  ['astro', 'pages/about.astro', null],
  ['sveltekit', 'src/routes/+page.svelte', '/'],
  ['sveltekit', 'src/routes/pricing/+page.md', '/pricing'],
  ['sveltekit', 'src/routes/(app)/claims/+page.server.ts', '/claims'],
  ['sveltekit', 'src/routes/claims/+page.js', '/claims'],
  ['sveltekit', 'src/routes/claims/[id]/+page.svelte', null],
  ['sveltekit', 'src/routes/+layout.svelte', null],
  ['sveltekit', 'src/routes/api/+server.ts', null],
]) {
  test(`${framework}: ${path} ${address === null ? 'gives no page' : `is the page ${address}`}`, () => {
    assert.equal(addressOf(path, framework), address);
  });
}

test('a project in a folder gives the pages in it alone', () => {
  const changes = [change('apps/site/app/pricing/page.tsx'), change('app/about/page.tsx'), change('apps/site-old/app/page.tsx')];

  assert.deepEqual(summary(routePages(changes, 'apps/site', 'next')), [['apps/site/app/pricing/page.tsx', '/pricing', 'changed']]);
});

test('Home is first, then the pages by address, with their changes\' reasons', () => {
  const changes = [
    change('app/quotes/page.tsx', 'D'),
    change('app/about/page.tsx', 'A'),
    change('app/page.tsx'),
    change('app/claims/page.tsx', 'R', 'app/claim/page.tsx'),
  ];

  assert.deepEqual(summary(routePages(changes, '', 'next')), [
    ['app/page.tsx', '/', 'changed'],
    ['app/about/page.tsx', '/about', 'new'],
    ['app/claims/page.tsx', '/claims', 'changed'],
    ['app/quotes/page.tsx', '/quotes', 'removed'],
  ]);
});

const svelte = (name, status) => change(`src/routes/a/${name}`, status);

for (const [name, changes, file, reason] of [
  ['new with its page file', [svelte('+page.server.ts', 'A'), svelte('+page.svelte', 'A')], '+page.svelte', 'new'],
  ['removed with its page file', [svelte('+page.svelte', 'D'), svelte('+page.ts')], '+page.svelte', 'removed'],
  ['changed when only its data file is new', [svelte('+page.server.ts', 'A')], '+page.server.ts', 'changed'],
  ['changed when only its data file is removed', [svelte('+page.js', 'D'), svelte('+page.svelte')], '+page.svelte', 'changed'],
  ['changed when one page file replaces another', [svelte('+page.md', 'D'), svelte('+page.svelte', 'A')], '+page.svelte', 'changed'],
]) {
  test(`a page of several files is listed once, as ${name}`, () => {
    assert.deepEqual(summary(routePages(changes, '', 'sveltekit')), [[`src/routes/a/${file}`, '/a', reason]]);
  });
}

test('without a framework no page is listed', () => {
  assert.deepEqual(routePages([change('app/page.tsx'), change('pages/index.vue')], '', null), []);
});

for (const [framework, paths, addresses] of [
  [
    'next',
    ['app/pricing/page.tsx', 'app/(info)/about/page.tsx', 'app/layout.tsx', 'app/claims/[id]/page.tsx', 'app/page.tsx', 'pages/help.tsx', 'pages/api/quote.ts'],
    ['/', '/about', '/help', '/pricing'],
  ],
  ['nuxt', ['pages/index.vue', 'pages/(marketing)/prices.vue', 'pages/pets/[id].vue', 'app/pages/pets/cats.vue'], ['/', '/pets/cats', '/prices']],
  ['astro', ['src/pages/terms.html', 'src/pages/blog/index.md', 'src/pages/_draft.astro', 'src/pages/[pet].astro'], ['/blog', '/terms']],
  ['sveltekit', ['src/routes/(app)/claims/+page.svelte', 'src/routes/+page.svelte', 'src/routes/claims/[id]/+page.svelte'], ['/', '/claims']],
]) {
  test(`${framework}'s page files give their addresses, Home first, without groups and pages with a parameter`, () => {
    assert.deepEqual(routeAddresses(paths, '', framework), addresses);
  });
}

test('a page of several files gives its address once, and a data file alone gives none', () => {
  const paths = ['src/routes/a/+page.server.ts', 'src/routes/a/+page.svelte', 'src/routes/b/+page.ts'];

  assert.deepEqual(routeAddresses(paths, '', 'sveltekit'), ['/a']);
});

test('a project in a folder gives the addresses of the pages in it alone', () => {
  assert.deepEqual(routeAddresses(['apps/site/app/pricing/page.tsx', 'app/about/page.tsx'], 'apps/site', 'next'), ['/pricing']);
});

test('without a framework no address is given and no folder has pages', () => {
  assert.deepEqual([routeAddresses(['app/page.tsx', 'pages/index.vue'], '', null), pageFolders('', null)], [[], []]);
});

for (const [framework, folders] of [
  ['next', ['app', 'src/app', 'pages', 'src/pages']],
  ['nuxt', ['pages', 'app/pages']],
  ['astro', ['src/pages']],
  ['sveltekit', ['src/routes']],
]) {
  test(`${framework}'s pages are in ${folders.join(', ')}`, () => {
    assert.deepEqual(pageFolders('', framework), folders);
  });
}

test('the page folders of a project in a folder are in it', () => {
  assert.deepEqual(pageFolders('apps/site', 'nuxt'), ['apps/site/pages', 'apps/site/app/pages']);
});

const nextsite = loadFixtures('nextsite');
const { commits } = parseLog(recorded(nextsite, 'log', { scope: 'all' }));

for (const [subject, expected] of [
  ['Start the site', [['app/page.tsx', '/', 'new'], ['app/pricing/page.tsx', '/pricing', 'new']]],
  ['Add an about page', [['app/(info)/about/page.tsx', '/about', 'new']]],
  ['Clearer prices', [['app/pricing/page.tsx', '/pricing', 'changed']]],
]) {
  test(`the nextsite set's ${subject} lists its pages`, () => {
    const commit = commits.find((candidate) => candidate.subject === subject);
    const changes = parseChanges(recorded(nextsite, 'changes', { hash: commit.hash, parent: commit.parents[0] ?? 'empty' }));

    assert.deepEqual(summary(routePages(changes, '', 'next')), expected);
  });
}

test('the nextsite set\'s uncommitted changes list Home and the new contact page', () => {
  const { changes } = parseUncommitted(recorded(nextsite, 'uncommitted'));

  assert.deepEqual(summary(routePages(changes, '', 'next')), [['app/page.tsx', '/', 'changed'], ['app/contact/page.tsx', '/contact', 'new']]);
});
