import { test } from 'node:test';
import assert from 'node:assert/strict';
import { logAgents, parseAgentPatterns } from '../js/agents.js';
import { checkedDrafts, draftTips, onlineDrafts, onlineMain, placeText, versionPlace } from '../js/draft-status.js';
import { parseLog, parseOriginHead, parseRefs, parseUpstreams, parseUserEmail, parseWorktrees } from '../js/parse.js';
import { layoutTimeline, mainBranch } from '../js/timeline.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;
const ROOT = '/repo/site';

// each line's commit is a minute older than the one before
function history(...lines) {
  return lines.map((line, at) => {
    const [hash, ...parents] = line.split(' ');
    return { hash, parents, author: 'Ana Lima', email: 'ana@example.com', time: 1700000000 - 60 * at, subject: `Change ${hash}`, coauthors: [] };
  });
}

const ref = (kind, prefix) => (short, hash, current = false) => ({ name: `${prefix}${short}`, short, kind, hash, current });
const branch = ref('branch', 'refs/heads/');
const remote = ref('remote', 'refs/remotes/');
const tag = ref('tag', 'refs/tags/');
const worktree = (path, head, fields = {}) => ({ path, head, branch: null, detached: false, bare: false, locked: null, prunable: false, ...fields });
const home = worktree(ROOT, 'B', { branch: 'refs/heads/main' });
const main = { ref: 'refs/heads/main', hash: 'B' };
const originMain = (hash) => ({ ref: 'refs/remotes/origin/main', hash });

function layout(commits, refs, { online = null, drafts = [], shown = true, expanded = [], target = null, versions = [] } = {}) {
  return layoutTimeline(
    {
      commits,
      agents: commits.map(() => []),
      refs,
      head: { hash: main.hash, ref: main.ref },
      originHead: null,
      worktrees: [home],
      root: ROOT,
      userEmail: null,
      unsaved: [],
      expanded: new Set(expanded),
      range: false,
      target,
      versions,
      online: { main: online, drafts, shown },
    },
    git,
  );
}

test('onlineMain is origin/HEAD\'s branch, else the main branch\'s upstream, else none', () => {
  const refs = [branch('main', 'B', true), remote('fork/main', 'F'), remote('origin/develop', 'D')];
  const upstreams = new Map([['refs/heads/main', 'refs/remotes/fork/main']]);

  assert.deepEqual(
    [
      onlineMain(refs, 'refs/remotes/origin/develop', upstreams),
      onlineMain(refs, null, upstreams),
      onlineMain(refs, 'refs/remotes/origin/gone', upstreams),
      onlineMain(refs, null, new Map([['refs/heads/main', null]])),
      onlineMain([], null, new Map()),
    ],
    [
      { ref: 'refs/remotes/origin/develop', hash: 'D' },
      { ref: 'refs/remotes/fork/main', hash: 'F' },
      { ref: 'refs/remotes/fork/main', hash: 'F' },
      null,
      null,
    ],
  );
});

test('onlineMain is none when the main branch\'s upstream is a local branch or is gone', () => {
  const refs = [branch('main', 'B', true), branch('trunk', 'T')];

  for (const upstream of ['refs/heads/trunk', 'refs/remotes/origin/main']) {
    assert.equal(onlineMain(refs, null, new Map([['refs/heads/main', upstream]])), null);
  }
});

test('draftTips asks about the local, detached and online drafts neither main branch reaches, newest first', () => {
  const commits = history('G1 O1', 'F1 B', 'T1 B', 'O1 B', 'X1 A', 'B A', 'A');
  const refs = [
    branch('feature', 'F1'), branch('main', 'B', true), branch('old', 'A'), remote('origin/gallery', 'G1'), remote('origin/main', 'O1'),
    remote('origin/merged', 'O1'), remote('origin/unloaded', 'Z'), tag('launch', 'X1'),
  ];
  const worktrees = [home, worktree('/repo/try', 'T1', { detached: true }), worktree('/repo/gone', 'X1', { detached: true, prunable: true })];

  assert.deepEqual(draftTips({ commits, refs, worktrees, main, online: originMain('O1') }), { bases: ['B', 'O1'], tips: ['G1', 'F1', 'T1'] });
});

test('draftTips orders the tips by their time, not the log\'s order, and names each once', () => {
  const commits = history('F1 B', 'G1 B', 'B').map((commit) => (commit.hash === 'F1' ? { ...commit, time: 1 } : commit));
  const refs = [branch('main', 'B', true), branch('feature', 'F1'), remote('origin/feature', 'F1'), remote('origin/gallery', 'G1')];

  assert.deepEqual(draftTips({ commits, refs, worktrees: [home], main, online: null }), { bases: ['B'], tips: ['G1', 'F1'] });
});

test('draftTips has one base when both main branches are at the same version', () => {
  const commits = history('F1 B', 'B');
  const refs = [branch('main', 'B', true), branch('feature', 'F1')];

  assert.deepEqual(draftTips({ commits, refs, worktrees: [home], main, online: originMain('B') }).bases, ['B']);
});

test('draftTips asks nothing without a draft or without a main branch', () => {
  const commits = history('F1 B', 'B');

  assert.equal(draftTips({ commits, refs: [branch('main', 'B', true), tag('launch', 'F1')], worktrees: [home], main, online: null }), null);
  assert.equal(draftTips({ commits, refs: [branch('feature', 'F1')], worktrees: [home], main: null, online: null }), null);
});

test('draftTips asks about the 100 newest drafts', () => {
  const names = Array.from({ length: 101 }, (_, at) => `d${at}`);
  const commits = history(...names.map((name) => `${name} B`), 'B');
  const refs = [branch('main', 'B', true), ...names.map((name) => remote(`origin/${name}`, name)).reverse()];

  assert.deepEqual(draftTips({ commits, refs, worktrees: [home], main, online: null }).tips, names.slice(0, 100));
});

test('onlineDrafts leaves out the branches a main branch or a local draft has, those combined by a squash, and unloaded ones', () => {
  const commits = history('G1 O1', 'S1 B', 'F2 F1', 'F1 B', 'O1 B', 'B A', 'A');
  const refs = [
    branch('feature', 'F1'), branch('main', 'B', true), remote('origin/ahead', 'F2'), remote('origin/feature', 'F1'), remote('origin/gallery', 'G1'),
    remote('origin/main', 'O1'), remote('origin/merged', 'A'), remote('origin/squashed', 'S1'), remote('origin/unloaded', 'Z'), tag('launch', 'G1'),
  ];

  assert.deepEqual(onlineDrafts(refs, commits, { B: [], O1: ['S1'] }).map(({ short }) => short), ['origin/gallery', 'origin/ahead']);
});

test('onlineDrafts gives none until the check has answered', () => {
  assert.deepEqual(onlineDrafts([branch('main', 'B', true), remote('origin/gallery', 'G1')], history('G1 B', 'B'), null), []);
});

test('onlineDrafts gives the 12 whose newest version is the newest, newest first', () => {
  const names = Array.from({ length: 13 }, (_, at) => `d${at}`);
  // the last in the log is the newest by its time
  const commits = history(...names.map((name) => `${name} B`), 'B').map((commit) => (commit.hash === 'd12' ? { ...commit, time: 1800000000 } : commit));
  const refs = [branch('main', 'B', true), ...names.map((name) => remote(`origin/${name}`, name))];

  assert.deepEqual(onlineDrafts(refs, commits, { B: [] }).map(({ hash }) => hash), ['d12', ...names.slice(0, 11)]);
});

const checkRefs = [branch('main', 'B', true), remote('origin/ahead', 'H1'), remote('origin/gallery', 'G2'), remote('origin/squashed', 'S1')];
const checkCommits = history('G2 G1', 'H1 B', 'G1 B', 'S1 B', 'B');
const lastCheck = { asked: { bases: ['B'], tips: ['H1', 'G1', 'S1'] }, combined: { B: ['S1'] } };
const checked = (asked, options = {}) => {
  const { drafts, ...rest } = checkedDrafts({ asked, last: lastCheck, refs: checkRefs, commits: checkCommits, shown: new Set(), ...options });
  return { drafts: drafts.map(({ short }) => short), ...rest };
};

test('checkedDrafts lays out the online drafts the check found in no main branch, leaving out the ones it didn\'t cover', () => {
  assert.deepEqual(checked(lastCheck.asked), { drafts: ['origin/ahead'], tips: ['H1', 'G1', 'S1'], combined: { B: ['S1'] } });
});

test('while a check with other drafts runs, the online drafts shown stay at their new versions, and the last answers hold', () => {
  const asked = { bases: ['B'], tips: ['G2', 'H1', 'S1'] };

  assert.deepEqual(checked(asked, { shown: new Set(['refs/remotes/origin/gallery']) }), {
    drafts: ['origin/gallery'], tips: ['H1', 'G1', 'S1'], combined: { B: ['S1'] },
  });
});

test('while a check with other main branches runs, the online drafts shown stay without an answer about where they are', () => {
  const asked = { bases: ['B', 'O1'], tips: lastCheck.asked.tips };

  assert.deepEqual(checked(asked, { shown: new Set(['refs/remotes/origin/ahead']) }), { drafts: ['origin/ahead'], tips: [], combined: null });
});

test('checkedDrafts knows nothing before the first answer, or with nothing to ask', () => {
  const nothing = { drafts: [], tips: [], combined: null };

  assert.deepEqual([checked(lastCheck.asked, { last: null }), checked(null)], [nothing, nothing]);
});

// L1 isn't online; O1 is new online; F2 and F1 are a local draft's, G1 an online one's; Q1 was combined online by a squash
const commits = history('G1 O1', 'F2 F1', 'F1 B', 'Q1 B', 'O1 A', 'B A', 'A');
const refs = [branch('main', 'B', true), branch('feature', 'F2'), branch('squashed', 'Q1'), remote('origin/main', 'O1'), remote('origin/gallery', 'G1')];
const tips = ['G1', 'F2', 'Q1'];
const combined = { B: [], O1: ['Q1'] };
const places = (hashes, options = {}) => {
  const online = 'online' in options ? options.online : originMain('O1');
  const asked = { commits, main, online, tips, combined, ...options };
  const timeline = options.timeline ?? layout(asked.commits, refs, { online, drafts: [remote('origin/gallery', 'G1')] });
  return hashes.map((hash) => versionPlace({ hash, timeline, ...asked }));
};

test('a version is online in the online main branch, not online yet in the folder\'s alone, else in its draft', () => {
  assert.deepEqual(places(['A', 'O1', 'B', 'F1', 'F2', 'G1']), ['online', 'online', 'notOnline', 'draft', 'draft', 'draft']);
});

test('a version of a draft combined by a squash has the status of the main branch that holds it', () => {
  assert.deepEqual(places(['Q1']), ['online']);
  assert.deepEqual(places(['Q1'], { combined: { B: ['Q1'], O1: [] } }), ['notOnline']);
});

test('without an online main branch only drafts have a status', () => {
  const options = { online: null, combined: { B: ['Q1'] } };

  assert.deepEqual(places(['A', 'B', 'F2', 'Q1'], options), [null, null, 'draft', null]);
});

test('while the check hasn\'t answered, only the versions a main branch reaches have a status', () => {
  assert.deepEqual(places(['O1', 'B', 'F2', 'G1', 'Q1'], { combined: null }), ['online', 'notOnline', null, null, null]);
});

test('a draft past the 100 the check covers has no status', () => {
  assert.deepEqual(places(['F2', 'F1', 'G1'], { tips: ['G1', 'Q1'] }), [null, null, 'draft']);
});

test('a version two stacked drafts have follows the one combined by a squash, and the rest stays in its draft', () => {
  const stacked = [...refs, branch('older', 'F1')];
  const options = { timeline: layout(commits, stacked, { online: originMain('O1') }), tips: [...tips, 'F1'], combined: { B: [], O1: ['F1'] } };

  assert.deepEqual(places(['F1', 'F2'], options), ['online', 'draft']);
});

test('a version of an expanded combined draft has the status of the main branch that combined it', () => {
  const merged = history('L1 M D1', 'D1 M', 'M A E1', 'E1 A', 'A');
  const tip = { ref: main.ref, hash: 'L1' };
  const online = originMain('M');
  const timeline = layout(merged, [branch('main', 'L1', true)], { online, expanded: ['L1', 'M'] });

  assert.deepEqual([timeline.rows.has('D1'), timeline.rows.has('E1')], [true, true]);
  assert.deepEqual(places(['D1', 'E1'], { commits: merged, timeline, main: tip, online, combined: { L1: [], M: [] } }), ['notOnline', 'online']);
});

test('a pinned version, one of Heres\' own and one older than the loaded history have no status', () => {
  const kept = { hash: 'k1', folderId: 'x', folder: ROOT, base: 'F2', time: 1, trigger: 'settled', agent: null, changes: [], more: 0, leftOut: 0 };
  const timeline = layout(commits, refs, { online: originMain('O1'), target: 'G1', versions: [kept] });

  assert.deepEqual([timeline.cards[0].kind, timeline.rows.has('k1')], ['pinned', true]);
  assert.deepEqual(places(['G1', 'k1', 'Z'], { timeline }), [null, null, null]);
});

test('placeText says each place in a website\'s folder and in any other, in plain words', () => {
  const text = (place, website) => placeText({ place, website, main, online: originMain('O1') }, plain);

  assert.deepEqual(['draft', 'notOnline', 'online'].map((place) => [text(place, true), text(place, false)]), [
    ['Only in this draft, not part of your site yet', 'Only in this draft, not part of the main version yet'],
    ['Not online yet', 'Not online yet'],
    ['Part of your site', 'Part of the main version online'],
  ]);
});

test('placeText names the main branches in git terms, the folder\'s own as the base without an online one', () => {
  const text = (place, online) => placeText({ place, website: true, main, online }, git);

  assert.deepEqual(['draft', 'notOnline', 'online'].map((place) => text(place, originMain('O1'))), [
    'Only on this branch, not merged into origin/main',
    'Merged into main, not pushed yet',
    'In origin/main',
  ]);
  assert.equal(text('draft', null), 'Only on this branch, not merged into main');
});

test('placeText has no line for no place', () => {
  assert.equal(placeText({ place: null, website: true, main, online: null }, plain), null);
});

function fixtureStatus(name) {
  const fixtures = loadFixtures(name);
  const reply = recorded(fixtures, 'refs');
  const parsed = parseRefs(reply);
  const originHead = parseOriginHead(reply);
  const log = parseLog(fixtures.requests.find((entry) => entry.kind === 'log').reply.data).commits;
  const worktrees = parseWorktrees(reply);
  const folderMain = mainBranch(parsed.refs, originHead);
  const online = onlineMain(parsed.refs, originHead, parseUpstreams(reply));
  const asked = draftTips({ commits: log, refs: parsed.refs, worktrees, main: folderMain, online });
  const reached = asked === null ? null : recorded(fixtures, 'combinedDrafts', asked).combined;
  const timeline = layoutTimeline(
    {
      commits: log,
      agents: logAgents(log, parseAgentPatterns(reply).patterns),
      refs: parsed.refs,
      head: parsed.head,
      originHead,
      worktrees,
      root: worktrees[0].path,
      userEmail: parseUserEmail(reply),
      unsaved: [],
      expanded: new Set(),
      range: false,
      target: null,
      online: { main: online, drafts: onlineDrafts(parsed.refs, log, reached), shown: true },
    },
    plain,
  );
  const subject = (hash) => log.find((commit) => commit.hash === hash)?.subject ?? null;
  const place = (hash) => versionPlace({ hash, timeline, commits: log, main: folderMain, online, tips: asked?.tips ?? [], combined: reached });
  const tracks = timeline.tracks.map((track) => ({
    name: track.name,
    start: subject(track.start),
    cards: timeline.cards.filter((card) => card.track === track.id).map((card) => [subject(card.hash), place(card.hash)]),
  }));
  return { online, asked, tracks, columns: timeline.columns };
}

test('the website fixture shows its two online drafts and New online, without the squash-combined one, each version with its status', () => {
  const { online, tracks, columns } = fixtureStatus('website');

  assert.deepEqual([online.ref, columns], ['refs/remotes/origin/main', 5]);
  assert.deepEqual(tracks.filter(({ name }) => name !== 'website'), [
    { name: 'Online draft: spring menu', start: 'Reword the dog plans', cards: [['Add a spring menu to the home page', 'draft']] },
    {
      name: 'Draft from Claude (cloud): gallery page',
      start: 'Say when we answer messages (#4)',
      cards: [['Make the gallery friendlier', 'draft'], ['Add a gallery page', 'draft']],
    },
    {
      name: 'New online',
      start: 'Reword the dog plans',
      cards: [['Say when we answer messages (#4)', 'online'], ['Add the dog breed list', 'online'], ['Fix a typo on the plans page', 'online']],
    },
    {
      name: 'Draft: new pricing page',
      start: 'Reword the dog plans',
      cards: [['Compare plans in a table', 'draft'], ['Add the new pricing page', 'draft']],
    },
    { name: 'Draft: bright running fox', start: 'Reword the dog plans', cards: [] },
    { name: 'Draft: quiet river', start: 'Change the hero text', cards: [['Try a darker theme', 'draft']] },
    { name: 'Draft: spring sale', start: 'Add a contact form', cards: [['Shorten the sale text', 'draft'], ['Add the spring sale banner', 'draft']] },
  ]);
  assert.ok(tracks.find(({ name }) => name === 'website').cards.every(([, place]) => place === 'online'));
});

test('the app fixture finds its online main branch by the upstream, has no draft to check, and its two newest versions aren\'t online yet', () => {
  const { online, asked, tracks, columns } = fixtureStatus('app');
  const placed = tracks[0].cards.map(([, place]) => place);

  assert.deepEqual([online.ref, asked, tracks.length, columns], ['refs/remotes/origin/main', null, 1, 1]);
  assert.deepEqual([placed.slice(0, 2), new Set(placed.slice(2))], [['notOnline', 'notOnline'], new Set(['online'])]);
});
