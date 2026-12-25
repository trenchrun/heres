import { test } from 'node:test';
import assert from 'node:assert/strict';
import { logAgents, parseAgentPatterns } from '../js/agents.js';
import { parseVersions } from '../js/kept-versions.js';
import { changesOf, refLabels } from '../js/labels.js';
import { parseLog, parseOriginHead, parseRefs, parseUserEmail, parseWorktrees, statusCount } from '../js/parse.js';
import { cardDetails, combinedName, layoutTimeline, mainBranch, trackNote, whoMadeIt } from '../js/timeline.js';
import { WORDS } from '../js/words.js';
import { loadFixtures, recorded } from './helpers.js';

const git = WORDS.gitTerms;
const plain = WORDS.plainWords;
const ROOT = '/repo/site';

function history(...lines) {
  return lines.map((line) => {
    const [hash, ...parents] = line.split(' ');
    return { hash, parents, author: 'Ana Lima', email: 'ana@example.com', time: 1700000000, subject: `Change ${hash}`, coauthors: [] };
  });
}

function withSubjects(commits, subjects) {
  return commits.map((commit) => (subjects[commit.hash] === undefined ? commit : { ...commit, subject: subjects[commit.hash] }));
}

const ref = (kind, prefix) => (short, hash, current = false) => ({ name: `${prefix}${short}`, short, kind, hash, current });
const branch = ref('branch', 'refs/heads/');
const remote = ref('remote', 'refs/remotes/');
const tag = ref('tag', 'refs/tags/');
const worktree = (path, head, fields = {}) => ({ path, head, branch: null, detached: false, bare: false, locked: null, prunable: false, ...fields });

function layout(commits, options = {}, words = git) {
  const refs = options.refs ?? [branch('main', commits[0].hash, true)];
  const current = refs.find((entry) => entry.current);
  const head = options.head ?? { hash: current?.hash ?? null, ref: current?.name ?? null };
  const worktrees = options.worktrees ?? [worktree(ROOT, head.hash, { branch: head.ref })];
  return layoutTimeline(
    {
      commits,
      agents: options.agents ?? commits.map(() => []),
      refs,
      head,
      originHead: options.originHead ?? null,
      worktrees,
      root: options.root ?? ROOT,
      userEmail: options.userEmail ?? null,
      unsaved: options.unsaved ?? [],
      expanded: options.expanded ?? new Set(),
      range: options.range ?? false,
      target: options.target ?? null,
      versions: options.versions ?? [],
      ...(options.online && { online: options.online }),
    },
    words,
  );
}

const KEYS = {
  version: (card) => card.hash,
  unsaved: (card) => `unsaved:${card.path}`,
  kept: (card) => `kept:${card.hash}`,
  pinned: (card) => `pinned:${card.hash}`,
};
const cardKey = (card) => KEYS[card.kind](card);
const placed = (timeline) => timeline.cards.map((card) => `${cardKey(card)}@${card.column}`);
const trackSpans = (timeline) => timeline.tracks.map(({ id, column, rows, start }) => ({ id, column, rows, start }));
const cardOf = (timeline, hash) => timeline.cards.find((card) => card.hash === hash);

test('a linear history is the main track in column 0, newest first', () => {
  const commits = history('C B', 'B A', 'A');
  const timeline = layout(commits, { refs: [branch('main', 'C', true), tag('launch', 'B')] });

  assert.deepEqual(timeline.tracks, [
    { id: 'main', kind: 'main', name: 'main', ref: 'refs/heads/main', worktree: ROOT, column: 0, rows: [0, 2], start: null, combinedBy: null },
  ]);
  assert.deepEqual(timeline.cards[1], {
    kind: 'version',
    hash: 'B',
    track: 'main',
    row: 1,
    column: 0,
    who: 'Ana Lima',
    agents: [],
    time: 1700000000,
    summary: 'Change B',
    combines: null,
    current: false,
    names: [],
    tags: ['launch'],
  });
  assert.deepEqual(
    { placed: placed(timeline), current: timeline.cards.map((card) => card.current), columns: timeline.columns },
    { placed: ['C@0', 'B@0', 'A@0'], current: [true, false, false], columns: 1 },
  );
  assert.deepEqual([[...timeline.rows], [...timeline.folders]], [[['C', 0], ['B', 1], ['A', 2]], [[ROOT, 'main']]]);
});

test('the main track is named by the main worktree\'s folder in plain words', () => {
  assert.equal(layout(history('B A', 'A'), {}, plain).tracks[0].name, 'site');
});

test('a draft forking from the main track is a side track that starts at its fork point', () => {
  const commits = history('F2 F1', 'F1 B', 'C B', 'B A', 'A');
  const timeline = layout(commits, { refs: [branch('feature', 'F2'), branch('main', 'C', true)] }, plain);

  assert.deepEqual(placed(timeline), ['F2@1', 'F1@1', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks[1], {
    id: 'draft:refs/heads/feature',
    kind: 'draft',
    name: 'Draft: feature',
    ref: 'refs/heads/feature',
    worktree: null,
    column: 1,
    rows: [0, 3],
    start: 'B',
    combinedBy: null,
  });
  assert.equal(timeline.columns, 2);
});

test('a merge on the main track folds its combined draft into its card, with the count and the draft\'s name', () => {
  const commits = withSubjects(history('M B F2', 'F2 F1', 'F1 A', 'B A', 'A'), { M: "Merge branch 'new-footer'" });
  const timeline = layout(commits);
  const merge = cardOf(timeline, 'M');

  assert.deepEqual(placed(timeline), ['M@0', 'B@0', 'A@0']);
  assert.deepEqual(merge.combines, { name: 'new footer', count: 2, expanded: false });
  assert.deepEqual([merge.summary, cardOf(layout(commits, {}, plain), 'M').summary], ['Merged new-footer', 'Combined Draft: new footer']);
  assert.deepEqual(timeline.tracks.map((track) => track.id), ['main']);
});

test('a merge whose subject names no draft keeps its subject and is marked as combining', () => {
  const commits = withSubjects(history('M B F1', 'F1 A', 'B A', 'A'), { M: 'Bring in the footer work' });
  const merge = cardOf(layout(commits, {}, plain), 'M');

  assert.deepEqual(
    { summary: merge.summary, combines: merge.combines },
    { summary: 'Bring in the footer work', combines: { name: null, count: 1, expanded: false } },
  );
});

test('a later merge counts only the versions an earlier merge didn\'t combine', () => {
  const commits = history('M2 C G1', 'G1 F1', 'C M1', 'M1 B F1', 'F1 A', 'B A', 'A');
  const timeline = layout(commits);

  assert.deepEqual(placed(timeline), ['M2@0', 'C@0', 'M1@0', 'B@0', 'A@0']);
  assert.deepEqual([cardOf(timeline, 'M2').combines.count, cardOf(timeline, 'M1').combines.count], [1, 1]);
});

test('a draft that merged the main track in is combined whole, its own merge a plain version', () => {
  const commits = history('M C D2', 'D2 Dm', 'Dm D1 B', 'D1 A', 'C B', 'B A', 'A');
  const timeline = layout(commits, { expanded: new Set(['M']) });

  assert.deepEqual(placed(timeline), ['M@0', 'D2@1', 'Dm@1', 'D1@1', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual([cardOf(timeline, 'M').combines, cardOf(timeline, 'Dm').combines], [{ name: null, count: 3, expanded: true }, null]);
  assert.deepEqual(trackSpans(timeline)[1], { id: 'combined:M', column: 1, rows: [1, 6], start: 'A' });
  assert.equal(timeline.tracks[1].combinedBy, 'M');
});

test('a squash merge is a plain version', () => {
  const commits = withSubjects(history('S B', 'B A', 'A'), { S: 'Add the footer (#3)' });
  const squash = cardOf(layout(commits, {}, plain), 'S');

  assert.deepEqual({ summary: squash.summary, combines: squash.combines }, { summary: 'Add the footer (#3)', combines: null });
});

test('of stacked drafts the newer one claims the versions and the older one is a name on its tip', () => {
  const commits = history('B2 B1', 'B1 A1', 'A1 C', 'C');
  const timeline = layout(commits, { refs: [branch('a', 'A1'), branch('b', 'B2'), branch('main', 'C', true)] }, plain);

  assert.deepEqual(placed(timeline), ['B2@1', 'B1@1', 'A1@1', 'C@0']);
  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [3, 3], start: null },
    { id: 'draft:refs/heads/b', column: 1, rows: [0, 3], start: 'C' },
  ]);
  assert.deepEqual(cardOf(timeline, 'A1').names, ['Draft: a']);
});

test('a worktree\'s draft with no versions is an empty track at its tip\'s card', () => {
  const commits = history('C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/new-idea', 'C', { branch: 'refs/heads/worktree-new-idea' })];
  const timeline = layout(commits, { refs: [branch('main', 'C', true), branch('worktree-new-idea', 'C')], worktrees }, plain);

  assert.deepEqual(timeline.tracks[1], {
    id: 'draft:refs/heads/worktree-new-idea',
    kind: 'draft',
    name: 'Draft: new idea',
    ref: 'refs/heads/worktree-new-idea',
    worktree: '/repo/new-idea',
    column: 1,
    rows: [0, 0],
    start: 'C',
    combinedBy: null,
  });
  assert.deepEqual(cardOf(timeline, 'C').names, []);
  assert.deepEqual([...timeline.folders], [[ROOT, 'main'], ['/repo/new-idea', 'draft:refs/heads/worktree-new-idea']]);
});

test('a worktree\'s draft inside a combined draft is an empty track at the merge, and the merge\'s own draft is no name', () => {
  const commits = withSubjects(history('M B F2', 'F2 F1', 'F1 A', 'B A', 'A'), { M: "Merge branch 'new-footer'" });
  const refs = [branch('main', 'M', true), branch('new-footer', 'F2'), branch('old-footer', 'F1')];
  const worktrees = [worktree(ROOT, 'M', { branch: 'refs/heads/main' }), worktree('/repo/footer', 'F1', { detached: true })];
  const timeline = layout(commits, { refs, worktrees });

  assert.deepEqual(trackSpans(timeline)[1], { id: 'worktree:/repo/footer', column: 1, rows: [0, 0], start: 'M' });
  assert.equal(timeline.tracks[1].combinedBy, 'M');
  assert.deepEqual(cardOf(timeline, 'M').names, ['old-footer']);
});

test('a detached worktree\'s draft is named by its folder', () => {
  const commits = history('T1 B', 'C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/quiet-river', 'T1', { detached: true })];
  const tracks = (words) => layout(commits, { refs: [branch('main', 'C', true)], worktrees }, words).tracks;

  assert.deepEqual(tracks(git)[1], {
    id: 'worktree:/repo/quiet-river',
    kind: 'draft',
    name: 'quiet-river (detached)',
    ref: null,
    worktree: '/repo/quiet-river',
    column: 1,
    rows: [0, 2],
    start: 'B',
    combinedBy: null,
  });
  assert.equal(tracks(plain)[1].name, 'Draft: quiet river');
});

test('a bare, prunable or unborn worktree has no draft', () => {
  const commits = history('T1 B', 'C B', 'B A', 'A');
  const worktrees = [
    worktree(ROOT, 'C', { branch: 'refs/heads/main' }),
    worktree('/repo/stale', 'T1', { detached: true, prunable: true }),
    worktree('/repo/unborn', null, { branch: 'refs/heads/unborn' }),
  ];
  const timeline = layout(commits, { refs: [branch('main', 'C', true)], worktrees });

  assert.deepEqual([placed(timeline), [...timeline.folders]], [['C@0', 'B@0', 'A@0'], [[ROOT, 'main'], ['/repo/unborn', 'main']]]);
});

test('versions only remote branches or tags reach are left out', () => {
  const commits = history('R1 C', 'T1 C', 'C');
  const timeline = layout(commits, { refs: [branch('main', 'C', true), remote('origin/feature', 'R1'), tag('old', 'T1'), tag('launch', 'C')] });

  assert.deepEqual([placed(timeline), cardOf(timeline, 'C').tags, [...timeline.rows]], [['C@0'], ['launch'], [['C', 0]]]);
});

test('a parent outside the loaded versions ends a track without a start, and a merge with nothing loaded to combine counts 0', () => {
  const commits = history('M B Z', 'F1 Y', 'B X');
  const timeline = layout(commits, { refs: [branch('main', 'M', true), branch('feature', 'F1')] });

  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [0, 2], start: null },
    { id: 'draft:refs/heads/feature', column: 1, rows: [1, 1], start: null },
  ]);
  assert.deepEqual(cardOf(timeline, 'M').combines, { name: null, count: 0, expanded: false });
});

test('a side track takes the leftmost column free from its first row to its start', () => {
  const commits = history('E D', 'P1 D', 'D C', 'R1 A', 'C B', 'Q1 B', 'B A', 'A');
  const refs = [branch('main', 'E', true), branch('p', 'P1'), branch('q', 'Q1'), branch('r', 'R1')];
  const timeline = layout(commits, { refs });

  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [0, 7], start: null },
    { id: 'draft:refs/heads/p', column: 1, rows: [1, 2], start: 'D' },
    { id: 'draft:refs/heads/r', column: 1, rows: [3, 7], start: 'A' },
    { id: 'draft:refs/heads/q', column: 2, rows: [5, 6], start: 'B' },
  ]);
  assert.equal(timeline.columns, 3);
});

test('the unsaved cards come first, the shown folder\'s first, each in its folder\'s track', () => {
  const commits = history('F1 B', 'C B', 'B A', 'A');
  const refs = [branch('feature', 'F1', true), branch('main', 'C')];
  const worktrees = [
    worktree(ROOT, 'C', { branch: 'refs/heads/main' }),
    worktree('/repo/try', 'B', { detached: true }),
    worktree('/repo/feature', 'F1', { branch: 'refs/heads/feature' }),
  ];
  const unsaved = [
    { hash: 'C', path: ROOT, count: 2 },
    { hash: 'B', path: '/repo/try', count: 3 },
    { hash: 'F1', path: '/repo/feature', count: 1 },
  ];
  const timeline = layout(commits, { refs, worktrees, root: '/repo/feature', unsaved });

  assert.deepEqual(placed(timeline), ['unsaved:/repo/feature@1', `unsaved:${ROOT}@0`, 'unsaved:/repo/try@2', 'F1@1', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual(timeline.cards[0], { kind: 'unsaved', path: '/repo/feature', track: 'draft:refs/heads/feature', row: 0, column: 1, count: 1 });
  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [1, 6], start: null },
    { id: 'draft:refs/heads/feature', column: 1, rows: [0, 5], start: 'B' },
    { id: 'worktree:/repo/try', column: 2, rows: [2, 5], start: 'B' },
  ]);
  assert.equal(cardOf(timeline, 'F1').current, true);
});

test('an expanded combined draft is a side track from its newest version to its start, combined by its merge', () => {
  const commits = history('M2 C G1', 'G1 F1', 'C M1', 'M1 B F1', 'F1 A', 'B A', 'A');
  const timeline = layout(commits, { expanded: new Set(['M2']) });

  assert.deepEqual(placed(timeline), ['M2@0', 'G1@1', 'C@0', 'M1@0', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks[1], {
    id: 'combined:M2',
    kind: 'combined',
    name: 'Change M2',
    ref: null,
    worktree: null,
    column: 1,
    rows: [1, 3],
    start: 'M1',
    combinedBy: 'M2',
  });
  assert.equal(cardOf(timeline, 'G1').track, 'combined:M2');
});

test('an expanded combined draft keeps its column free up to its merge', () => {
  const commits = withSubjects(history('M B F1', 'P1 B', 'F1 A', 'B A', 'A'), { M: "Merge branch 'footer'" });
  const timeline = layout(commits, { refs: [branch('main', 'M', true), branch('p', 'P1')], expanded: new Set(['M']) });

  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [0, 4], start: null },
    { id: 'combined:M', column: 1, rows: [2, 4], start: 'A' },
    { id: 'draft:refs/heads/p', column: 2, rows: [1, 3], start: 'B' },
  ]);
  assert.equal(timeline.tracks[1].name, 'footer');
});

test('a target inside a combined draft expands it', () => {
  const commits = history('M2 C G1', 'G1 F1', 'C M1', 'M1 B F1', 'F1 A', 'B A', 'A');
  const timeline = layout(commits, { target: 'F1' });

  assert.deepEqual(placed(timeline), ['M2@0', 'C@0', 'M1@0', 'F1@1', 'B@0', 'A@0']);
  assert.deepEqual([cardOf(timeline, 'M1').combines.expanded, cardOf(timeline, 'M2').combines.expanded], [true, false]);
  assert.deepEqual(trackSpans(timeline)[1], { id: 'combined:M1', column: 1, rows: [3, 5], start: 'A' });
});

test('a target on no track is a pinned card at the top', () => {
  const commits = history('R1 C', 'C B', 'B');
  const timeline = layout(commits, { refs: [branch('main', 'C', true), remote('origin/main', 'R1')], target: 'R1' });

  assert.deepEqual(placed(timeline), ['pinned:R1@0', 'C@0', 'B@0']);
  assert.deepEqual(timeline.cards[0], { kind: 'pinned', hash: 'R1', row: 0, column: 0, who: 'Ana Lima', agents: [], time: 1700000000, summary: 'Change R1' });
  assert.deepEqual([...timeline.rows], [['R1', 0], ['C', 1], ['B', 2]]);
});

test('a target that isn\'t loaded pins nothing', () => {
  assert.deepEqual(placed(layout(history('C B', 'B'), { target: 'Z' })), ['C@0', 'B@0']);
});

test('a range is one track of every version in log order, without drafts, unsaved cards or combined drafts', () => {
  const commits = withSubjects(history('M B F1', 'F1 A', 'B A', 'A'), { M: "Merge branch 'footer'" });
  const worktrees = [worktree(ROOT, 'M', { branch: 'refs/heads/main' }), worktree('/repo/footer', 'F1', { branch: 'refs/heads/footer' })];
  const unsaved = [{ hash: 'M', path: ROOT, count: 1 }];
  const timeline = layout(commits, { refs: [branch('main', 'M', true), branch('footer', 'F1')], worktrees, unsaved, range: true }, plain);

  assert.deepEqual(placed(timeline), ['M@0', 'F1@0', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks, [
    { id: 'range', kind: 'range', name: 'Versions in the range', ref: null, worktree: null, column: 0, rows: [0, 3], start: null, combinedBy: null },
  ]);
  assert.deepEqual([cardOf(timeline, 'M').combines, cardOf(timeline, 'M').summary, cardOf(timeline, 'F1').names], [null, "Merge branch 'footer'", []]);
});

test('without commits the timeline is empty', () => {
  const timeline = layoutTimeline(
    { commits: [], agents: [], refs: [], head: { hash: null, ref: 'refs/heads/main' }, originHead: null, worktrees: [], root: ROOT, userEmail: null,
      unsaved: [], expanded: new Set(), range: false, target: null },
    plain,
  );

  assert.deepEqual(timeline, { tracks: [], cards: [], columns: 0, rows: new Map(), folders: new Map() });
});

test('without a main branch the main track is HEAD\'s, and its branch is no draft', () => {
  const commits = history('F1 B', 'C B', 'B A', 'A');
  const timeline = layout(commits, { refs: [branch('feature', 'F1'), branch('trunk', 'C', true)] });

  assert.deepEqual(
    timeline.tracks.map(({ id, name, ref }) => ({ id, name, ref })),
    [{ id: 'main', name: 'trunk', ref: 'refs/heads/trunk' }, { id: 'draft:refs/heads/feature', name: 'feature', ref: 'refs/heads/feature' }],
  );
});

test('a detached HEAD without a main branch is the main track, named HEAD in git terms', () => {
  const commits = history('C B', 'B A', 'A');
  const timeline = layout(commits, { refs: [], head: { hash: 'B', ref: null }, worktrees: [worktree(ROOT, 'B', { detached: true })] });

  assert.deepEqual([placed(timeline), timeline.tracks[0].name, timeline.tracks[0].worktree], [['B@0', 'A@0'], 'HEAD', null]);
});

const claude = [{ name: 'Claude', role: 'author', identity: 'Claude <noreply@anthropic.com>' }];
// the online copy's main branch at `hash`, with the online drafts to lay out
const onlineAt = (hash, drafts = [], shown = true) => ({ main: { ref: 'refs/remotes/origin/main', hash }, drafts, shown });

test('the versions only the online main branch has are the New online track, from the main track\'s newest version', () => {
  const commits = history('O2 O1', 'O1 B', 'B A', 'A');
  const refs = [branch('main', 'B', true), remote('origin/main', 'O2')];
  const timeline = layout(commits, { refs, online: onlineAt('O2') }, plain);

  assert.deepEqual(placed(timeline), ['O2@1', 'O1@1', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks[1], {
    id: 'online',
    kind: 'online',
    name: 'New online',
    ref: 'refs/remotes/origin/main',
    worktree: null,
    column: 1,
    rows: [0, 2],
    start: 'B',
    combinedBy: null,
  });
  assert.equal(layout(commits, { refs, online: onlineAt('O2') }).tracks[1].name, 'New on origin/main');
});

test('an online main branch with nothing new, behind or level, has no track', () => {
  const commits = history('B A', 'A');

  for (const hash of ['A', 'B']) {
    assert.deepEqual(layout(commits, { online: onlineAt(hash) }), layout(commits));
  }
});

test('a cloud draft from the online main branch\'s newest version claims only its own versions', () => {
  const commits = history('G2 G1', 'G1 O2', 'O2 O1', 'O1 B', 'B A', 'A');
  const gallery = remote('origin/claude/gallery-page-b306uy', 'G2');
  const agents = commits.map(({ hash }) => (hash === 'G1' ? claude : []));
  const timeline = layout(commits, { agents, refs: [branch('main', 'B', true), remote('origin/main', 'O2'), gallery], online: onlineAt('O2', [gallery]) }, plain);

  assert.deepEqual(placed(timeline), ['G2@1', 'G1@1', 'O2@2', 'O1@2', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks[1], {
    id: 'online:refs/remotes/origin/claude/gallery-page-b306uy',
    kind: 'onlineDraft',
    name: 'Draft from Claude (cloud): gallery page',
    ref: 'refs/remotes/origin/claude/gallery-page-b306uy',
    worktree: null,
    column: 1,
    rows: [0, 2],
    start: 'O2',
    combinedBy: null,
  });
});

test('a claude/ branch is Claude\'s draft only by the versions its own track claims', () => {
  const commits = history('G1 O1', 'O1 B', 'B');
  const gallery = remote('origin/claude/gallery-page-b306uy', 'G1');
  const agents = commits.map(({ hash }) => (hash === 'O1' ? claude : []));

  assert.equal(layout(commits, { agents, refs: [branch('main', 'B', true)], online: onlineAt('O1', [gallery]) }, plain).tracks[1].name, 'Online draft: gallery page');
});

test('a cloud draft from an older online version starts at that version\'s card', () => {
  const commits = history('G1 O1', 'O2 O1', 'O1 B', 'B');
  const gallery = remote('origin/claude/gallery', 'G1');
  const timeline = layout(commits, { refs: [branch('main', 'B', true)], online: onlineAt('O2', [gallery]) });

  assert.deepEqual(trackSpans(timeline).slice(1), [
    { id: 'online:refs/remotes/origin/claude/gallery', column: 1, rows: [0, 2], start: 'O1' },
    { id: 'online', column: 2, rows: [1, 3], start: 'B' },
  ]);
});

test('a remote branch ahead of its local draft is a track of its own, from the local draft\'s card', () => {
  const commits = history('F3 F2', 'F2 F1', 'F1 B', 'B A', 'A');
  const sale = remote('origin/spring-sale', 'F3');
  const timeline = layout(commits, { refs: [branch('main', 'B', true), branch('spring-sale', 'F2'), sale], online: onlineAt('B', [sale]) }, plain);

  assert.deepEqual(placed(timeline), ['F3@1', 'F2@2', 'F1@2', 'B@0', 'A@0']);
  assert.deepEqual(timeline.tracks.slice(1).map(({ name, start }) => ({ name, start })), [
    { name: 'Online draft: spring sale', start: 'F2' },
    { name: 'Draft: spring sale', start: 'B' },
  ]);
});

test('an online draft whose versions are all claimed has no track and no name on a card', () => {
  const commits = history('F2 F1', 'F1 B', 'B A', 'A');
  const refs = [branch('main', 'B', true), branch('spring-sale', 'F2')];
  const drafts = [remote('origin/spring-sale', 'F2'), remote('origin/older-sale', 'F1'), remote('origin/unloaded', 'Z')];

  assert.deepEqual(layout(commits, { refs, online: onlineAt('B', drafts) }), layout(commits, { refs }));
});

test('of stacked online drafts the first given claims the versions they share', () => {
  const commits = history('G2 G1', 'G1 B', 'B');
  const [newer, older] = [remote('origin/newer', 'G2'), remote('origin/older', 'G1')];
  const ids = (drafts) => layout(commits, { refs: [branch('main', 'B', true)], online: onlineAt('B', drafts) }).tracks.slice(1).map(({ id, start }) => [id, start]);

  assert.deepEqual(
    [ids([newer, older]), ids([older, newer])],
    [
      [['online:refs/remotes/origin/newer', 'B']],
      [['online:refs/remotes/origin/newer', 'G1'], ['online:refs/remotes/origin/older', 'B']],
    ],
  );
});

test('a main branch that diverged from the online one keeps its versions, and New online starts where they part', () => {
  const commits = history('L1 B', 'O1 B', 'B A', 'A');
  const timeline = layout(commits, { refs: [branch('main', 'L1', true)], online: onlineAt('O1') });

  assert.deepEqual(placed(timeline), ['L1@0', 'O1@1', 'B@0', 'A@0']);
  assert.equal(timeline.tracks[1].start, 'B');
});

test('a merge on the online main branch folds its combined draft into its card, and expands beside the New online track', () => {
  const commits = withSubjects(history('M O1 F2', 'F2 F1', 'F1 B', 'O1 B', 'B A', 'A'), { M: 'Merge pull request #5 from ana/new-footer' });
  const online = onlineAt('M');
  const folded = layout(commits, { refs: [branch('main', 'B', true)], online }, plain);
  const expanded = layout(commits, { refs: [branch('main', 'B', true)], online, expanded: new Set(['M']) });

  assert.deepEqual([placed(folded), cardOf(folded, 'M').summary, cardOf(folded, 'M').combines], [
    ['M@1', 'O1@1', 'B@0', 'A@0'],
    'Combined Draft: new footer',
    { name: 'new footer', count: 2, expanded: false },
  ]);
  assert.deepEqual(placed(expanded), ['M@1', 'F2@2', 'F1@2', 'O1@1', 'B@0', 'A@0']);
  assert.deepEqual(expanded.tracks.slice(1).map(({ id, start, combinedBy }) => ({ id, start, combinedBy })), [
    { id: 'online', start: 'B', combinedBy: null },
    { id: 'combined:M', start: 'B', combinedBy: 'M' },
  ]);
});

test('a draft combined by the main track\'s merge stays there when the online main branch combined it too', () => {
  const commits = history('L1 B F1', 'O1 B F1', 'F1 A', 'B A', 'A');
  const timeline = layout(commits, { refs: [branch('main', 'L1', true)], online: onlineAt('O1') });

  assert.deepEqual([cardOf(timeline, 'L1').combines.count, cardOf(timeline, 'O1').combines.count], [1, 0]);
});

test('hidden, the online main branch still claims its versions, and a draft from one starts from the nearest shown version', () => {
  const commits = history('F1 O2', 'G1 O2', 'O2 O1', 'O1 B', 'B A', 'A');
  const refs = [branch('main', 'B', true), branch('feature', 'F1')];
  const timeline = layout(commits, { refs, online: onlineAt('O2', [remote('origin/gallery', 'G1')], false) });

  assert.deepEqual(placed(timeline), ['F1@1', 'B@0', 'A@0']);
  assert.deepEqual(trackSpans(timeline).slice(1), [{ id: 'draft:refs/heads/feature', column: 1, rows: [0, 1], start: 'B' }]);
});

test('hidden, a draft combined online shows neither its versions nor its merge, even when expanded', () => {
  const commits = history('F3 F1', 'M B F1', 'F1 A', 'B A', 'A');
  const refs = [branch('main', 'B', true), branch('feature', 'F3')];
  const timeline = layout(commits, { refs, online: onlineAt('M', [], false), expanded: new Set(['M']) });

  assert.deepEqual([placed(timeline), timeline.tracks[1].start], [['F3@1', 'B@0', 'A@0'], 'A']);
});

test('hidden, a draft at an online version is an empty track from the nearest shown version for a worktree, else no name', () => {
  const commits = history('O1 B', 'B A', 'A');
  const refs = [branch('main', 'B', true), branch('idea', 'O1'), branch('worktree-new-idea', 'O1')];
  const worktrees = [worktree(ROOT, 'B', { branch: 'refs/heads/main' }), worktree('/repo/new-idea', 'O1', { branch: 'refs/heads/worktree-new-idea' })];
  const timeline = layout(commits, { refs, worktrees, online: onlineAt('O1', [], false) });

  assert.deepEqual(trackSpans(timeline).slice(1), [{ id: 'draft:refs/heads/worktree-new-idea', column: 1, rows: [0, 0], start: 'B' }]);
  assert.deepEqual(cardOf(timeline, 'B').names, []);
});

test('hidden, a target only the online main branch has is a pinned card at the top', () => {
  const timeline = layout(history('O1 B', 'B'), { refs: [branch('main', 'B', true)], online: onlineAt('O1', [], false), target: 'O1' });

  assert.deepEqual(placed(timeline), ['pinned:O1@0', 'B@0']);
});

test('a range is laid out the same with an online copy', () => {
  const commits = history('G1 O1', 'O1 B', 'B');
  const refs = [branch('main', 'B', true)];

  assert.deepEqual(
    layout(commits, { refs, range: true, online: onlineAt('O1', [remote('origin/gallery', 'G1')]) }),
    layout(commits, { refs, range: true }),
  );
});

const FOLDER_ID = '7e3872bc71392013';
const kept = (hash, base, time, fields = {}) => ({
  hash,
  folderId: FOLDER_ID,
  folder: ROOT,
  base,
  time,
  trigger: 'settled',
  agent: null,
  changes: [{ status: 'M', path: 'index.html' }],
  more: 0,
  leftOut: 0,
  ...fields,
});
const elsewhere = (path) => ({ folder: path, folderId: path });

test('versions on a shown commit take the rows right above its card, newest first, on their folder\'s track', () => {
  const versions = [kept('v1', 'B', 100), kept('v3', 'B', 300, { trigger: 'turn', leftOut: 2 }), kept('v2', 'B', 200)];
  const timeline = layout(history('C B', 'B A', 'A'), { versions });

  assert.deepEqual(placed(timeline), ['C@0', 'kept:v3@0', 'kept:v2@0', 'kept:v1@0', 'B@0', 'A@0']);
  assert.deepEqual(timeline.cards[1], {
    kind: 'kept',
    hash: 'v3',
    track: 'main',
    row: 1,
    column: 0,
    who: 'Heres',
    agent: null,
    time: 300,
    summary: 'index.html changed',
    folder: ROOT,
    compareWith: 'v2',
    trigger: 'turn',
    leftOut: 2,
  });
  assert.deepEqual([timeline.tracks[0].rows, timeline.rows.get('v1'), timeline.rows.get('B')], [[0, 5], 3, 4]);
});

test('a version of a worktree whose draft has commits goes on the draft\'s track', () => {
  const commits = history('F2 F1', 'F1 B', 'C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/feature', 'F2', { branch: 'refs/heads/feature' })];
  const versions = [kept('v1', 'F2', 100, elsewhere('/repo/feature'))];
  const timeline = layout(commits, { refs: [branch('main', 'C', true), branch('feature', 'F2')], worktrees, versions });

  assert.deepEqual(placed(timeline), ['kept:v1@1', 'F2@1', 'F1@1', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual(trackSpans(timeline)[1], { id: 'draft:refs/heads/feature', column: 1, rows: [0, 4], start: 'B' });
});

test('a version of a worktree whose draft has no commits starts the draft\'s track, which gets its column', () => {
  const commits = history('C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/new-idea', 'C', { branch: 'refs/heads/worktree-new-idea' })];
  const versions = [kept('v1', 'C', 100, elsewhere('/repo/new-idea')), kept('m1', 'C', 50)];
  const timeline = layout(commits, { refs: [branch('main', 'C', true), branch('worktree-new-idea', 'C')], worktrees, versions });

  assert.deepEqual(placed(timeline), ['kept:v1@1', 'kept:m1@0', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual(trackSpans(timeline), [
    { id: 'main', column: 0, rows: [1, 4], start: null },
    { id: 'draft:refs/heads/worktree-new-idea', column: 1, rows: [0, 2], start: 'C' },
  ]);
  assert.equal(timeline.columns, 2);
});

test('a version on a commit outside its folder\'s track, or of a folder without a track, goes on the commit\'s track', () => {
  const commits = history('F1 B', 'C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/feature', 'F1', { branch: 'refs/heads/feature' })];
  const versions = [kept('f1', 'A', 100, elsewhere('/repo/feature')), kept('g1', 'F1', 200, elsewhere('/repo/gone'))];
  const timeline = layout(commits, { refs: [branch('main', 'C', true), branch('feature', 'F1')], worktrees, versions });

  assert.deepEqual(placed(timeline), ['kept:g1@1', 'F1@1', 'C@0', 'B@0', 'kept:f1@0', 'A@0']);
  assert.deepEqual([cardOf(timeline, 'f1').track, cardOf(timeline, 'g1').track], ['main', 'draft:refs/heads/feature']);
});

test('a version on a commit inside a collapsed combined draft shows on the draft\'s track once it expands', () => {
  const commits = withSubjects(history('M B F2', 'F2 F1', 'F1 A', 'B A', 'A'), { M: "Merge branch 'new-footer'" });
  const versions = [kept('v1', 'F1', 100)];

  assert.deepEqual(placed(layout(commits, { versions })), ['M@0', 'B@0', 'A@0']);
  const expanded = layout(commits, { versions, expanded: new Set(['M']) });
  assert.deepEqual(placed(expanded), ['M@0', 'F2@1', 'kept:v1@1', 'F1@1', 'B@0', 'A@0']);
  assert.equal(cardOf(expanded, 'v1').track, 'combined:M');
});

test('a version on a commit that isn\'t shown or isn\'t loaded is left out', () => {
  const commits = history('R1 C', 'C B', 'B');
  const versions = [kept('v1', 'R1', 100), kept('v2', 'Z', 200)];

  assert.deepEqual(placed(layout(commits, { refs: [branch('main', 'C', true), remote('origin/main', 'R1')], versions })), ['C@0', 'B@0']);
});

test('a version target whose commit isn\'t shown or isn\'t loaded is a pinned card at the top', () => {
  const commits = history('R1 C', 'C B', 'B');
  const refs = [branch('main', 'C', true), remote('origin/main', 'R1')];
  const versions = [kept('v1', 'R1', 100, { agent: 'Claude' }), kept('v2', 'Z', 200)];
  const timeline = layout(commits, { refs, versions, target: 'v1' });

  assert.deepEqual(placed(timeline), ['pinned:v1@0', 'C@0', 'B@0']);
  assert.deepEqual(timeline.cards[0], { kind: 'pinned', hash: 'v1', row: 0, column: 0, who: 'Claude', agents: [], time: 100, summary: 'index.html changed' });
  assert.deepEqual(placed(layout(commits, { refs, versions, target: 'v2' })), ['pinned:v2@0', 'C@0', 'B@0']);
});

test('a version target on a commit inside a combined draft expands it', () => {
  const commits = withSubjects(history('M B F2', 'F2 F1', 'F1 A', 'B A', 'A'), { M: "Merge branch 'new-footer'" });

  assert.deepEqual(placed(layout(commits, { versions: [kept('v1', 'F1', 100)], target: 'v1' })), ['M@0', 'F2@1', 'kept:v1@1', 'F1@1', 'B@0', 'A@0']);
});

test('versions without a commit go on their folders\' tracks after the unsaved cards, newest first', () => {
  const commits = history('C B', 'B A', 'A');
  const worktrees = [worktree(ROOT, 'C', { branch: 'refs/heads/main' }), worktree('/repo/new-idea', 'C', { branch: 'refs/heads/worktree-new-idea' })];
  const versions = [
    kept('n1', null, 100),
    kept('n2', null, 200),
    kept('n3', null, 150, elsewhere('/repo/new-idea')),
    kept('n4', null, 50, elsewhere('/repo/gone')),
  ];
  const unsaved = [{ hash: 'C', path: ROOT, count: 1 }];
  const timeline = layout(commits, { refs: [branch('main', 'C', true), branch('worktree-new-idea', 'C')], worktrees, unsaved, versions });

  assert.deepEqual(placed(timeline), [`unsaved:${ROOT}@0`, 'kept:n2@0', 'kept:n3@1', 'kept:n1@0', 'kept:n4@0', 'C@0', 'B@0', 'A@0']);
  assert.deepEqual([cardOf(timeline, 'n1').compareWith, cardOf(timeline, 'n2').compareWith], ['empty', 'n1']);
});

test('without commits, versions are one main track after the unsaved cards, named as the main track', () => {
  const versions = [kept('n2', null, 200), kept('n1', null, 100)];
  const timelineIn = (words) =>
    layoutTimeline(
      {
        commits: [], agents: [], refs: [], head: { hash: null, ref: 'refs/heads/main' }, originHead: null,
        worktrees: [worktree(ROOT, null, { branch: 'refs/heads/main' })], root: ROOT, userEmail: null,
        unsaved: [{ hash: null, path: ROOT, count: 2 }], expanded: new Set(), range: false, target: null, versions,
      },
      words,
    );
  const timeline = timelineIn(plain);

  assert.deepEqual(timeline.tracks, [
    { id: 'main', kind: 'main', name: 'site', ref: 'refs/heads/main', worktree: ROOT, column: 0, rows: [0, 2], start: null, combinedBy: null },
  ]);
  assert.deepEqual(
    { placed: placed(timeline), columns: timeline.columns, rows: [...timeline.rows], folders: [...timeline.folders] },
    { placed: [`unsaved:${ROOT}@0`, 'kept:n2@0', 'kept:n1@0'], columns: 1, rows: [['n2', 1], ['n1', 2]], folders: [[ROOT, 'main']] },
  );
  assert.equal(timelineIn(git).tracks[0].name, 'HEAD');
});

test('with a range open, versions aren\'t shown', () => {
  assert.deepEqual(placed(layout(history('C B', 'B A', 'A'), { range: true, versions: [kept('v1', 'B', 100), kept('n1', null, 50)] })), ['C@0', 'B@0', 'A@0']);
});

test('a version card is by its agent, else by Heres, in both vocabularies, with the summary of its changes', () => {
  const images = [{ status: 'A', path: 'images/a.png' }, { status: 'A', path: 'images/b.png' }];
  const versions = [kept('v2', 'B', 200, { agent: 'Claude' }), kept('v1', 'B', 100, { changes: images })];
  const cards = (words) => layout(history('B A', 'A'), { versions }, words).cards.filter((card) => card.kind === 'kept');

  for (const words of [git, plain]) {
    assert.deepEqual(
      cards(words).map(({ who, agent, summary }) => ({ who, agent, summary })),
      [{ who: 'Claude', agent: 'Claude', summary: 'index.html changed' }, { who: 'Heres', agent: null, summary: '2 images added' }],
    );
  }
});

const someone = { name: 'x', short: 'x', kind: 'branch', current: false };

test('mainBranch prefers origin/HEAD\'s branch as a local branch, then the remote branch, then main, then master', () => {
  const local = { ...someone, name: 'refs/heads/develop', hash: '1' };
  const tracking = { ...someone, name: 'refs/remotes/origin/develop', kind: 'remote', hash: '2' };
  const main = { ...someone, name: 'refs/heads/main', hash: '3' };
  const master = { ...someone, name: 'refs/heads/master', hash: '4' };
  const origin = 'refs/remotes/origin/develop';

  assert.deepEqual(
    [
      mainBranch([master, main, tracking, local], origin),
      mainBranch([master, main, tracking], origin),
      mainBranch([master, main], origin),
      mainBranch([master, main], null),
      mainBranch([master], null),
      mainBranch([], origin),
    ],
    [
      { ref: 'refs/heads/develop', hash: '1' },
      { ref: 'refs/remotes/origin/develop', hash: '2' },
      { ref: 'refs/heads/main', hash: '3' },
      { ref: 'refs/heads/main', hash: '3' },
      { ref: 'refs/heads/master', hash: '4' },
      null,
    ],
  );
});

const agent = { name: 'Claude', role: 'co-author', identity: 'Claude <noreply@anthropic.com>' };
const sam = { author: 'Sam Rivera', email: 'Sam@Example.com' };

test('whoMadeIt names an agent commit by its agents', () => {
  const codex = { name: 'Codex', role: 'author', identity: 'Codex <noreply@openai.com>' };

  assert.deepEqual(
    [whoMadeIt(sam, [agent], 'sam@example.com', plain), whoMadeIt(sam, [codex, agent], null, plain)],
    ['Claude', 'Codex and Claude'],
  );
});

test('whoMadeIt says You for the user.email in another case, else the author', () => {
  assert.deepEqual(
    [whoMadeIt(sam, [], 'sam@EXAMPLE.com', plain), whoMadeIt(sam, [], 'ana@example.com', plain), whoMadeIt(sam, [], null, plain)],
    ['You', 'Sam Rivera', 'Sam Rivera'],
  );
});

const shown = (fields = {}) => ({
  hash: 'a1',
  parents: ['b2'],
  author: 'Sam Rivera',
  authorEmail: 'Sam@Example.com',
  authorTime: 1700000000,
  committer: 'GitHub',
  committerEmail: 'noreply@github.com',
  committerTime: 1700000500,
  message: 'Add the plans page',
  ...fields,
});
const fullDate = new Intl.DateTimeFormat(undefined, { dateStyle: 'full', timeStyle: 'short' }).format(1700000000 * 1000);
const noMarks = { detached: [], branches: new Map() };
const labelsOf = (refs, words, marks = noMarks) =>
  refLabels(refs, { hash: 'z9', ref: 'refs/heads/main' }, marks, [], words).get('a1') ?? [];

test('cardDetails says You for a version by the user.email, when it was made in full, and no description for a summary alone', () => {
  assert.deepEqual(cardDetails({ commit: shown(), agents: [], labels: [], userEmail: 'sam@example.com', main: 'refs/heads/main' }, plain), {
    who: 'You',
    identities: [],
    when: fullDate,
    description: '',
    replies: [],
    names: [],
    tags: [],
  });
});

test('cardDetails names an agent\'s version by the agent, with each agent\'s matched identity, and keeps its description', () => {
  const codex = { name: 'Codex', role: 'author', identity: 'Codex <noreply@openai.com>' };
  const commit = shown({ message: 'Reword the dog plans\nfor the spring\n\nShorter lines.\n\nAnd a list:\n- one' });

  assert.deepEqual(cardDetails({ commit, agents: [codex, agent], labels: [], userEmail: 'sam@example.com', main: null }, git), {
    who: 'Codex and Claude',
    identities: ['Codex (author: Codex <noreply@openai.com>)', 'Claude (co-author: Claude <noreply@anthropic.com>)'],
    when: fullDate,
    description: 'Shorter lines.\n\nAnd a list:\n- one',
    replies: [],
    names: [],
    tags: [],
  });
});

test('cardDetails names someone else\'s version by its author', () => {
  assert.equal(cardDetails({ commit: shown(), agents: [], labels: [], userEmail: 'ana@example.com', main: null }, plain).who, 'Sam Rivera');
});

const cardTexts = (message) => {
  const { description, replies } = cardDetails({ commit: shown({ message }), agents: [], labels: [], userEmail: null, main: null }, plain);
  return { description, replies };
};

test('cardDetails takes the reply lines out of the description, in the message\'s order whatever their review', () => {
  const lines = ['Heres-Reply: 1f3a-3 Made the heading', '  friendlier', 'Heres-Reply: 2b4c-1 Shortened the sale text', 'Co-Authored-By: Claude <noreply@anthropic.com>'];

  assert.deepEqual(cardTexts(`Reword the home page\n\nEasier to read.\n\n${lines.join('\n')}\n`), {
    description: 'Easier to read.\n\nCo-Authored-By: Claude <noreply@anthropic.com>',
    replies: [{ number: 3, text: 'Made the heading friendlier' }, { number: 1, text: 'Shortened the sale text' }],
  });
});

test('cardDetails has no description for a body of reply lines alone', () => {
  assert.deepEqual(cardTexts('Reword the home page\n\nHeres-Reply: 1f3a-3 Made the heading friendlier\n'), {
    description: '',
    replies: [{ number: 3, text: 'Made the heading friendlier' }],
  });
});

test('cardDetails keeps the whole body when a reply line stands in the summary', () => {
  assert.deepEqual(cardTexts('Heres-Reply: 1f3a-3 Made the heading friendlier\n\nEasier to read.\n\nOn phones too.'), {
    description: 'Easier to read.\n\nOn phones too.',
    replies: [{ number: 3, text: 'Made the heading friendlier' }],
  });
});

test('cardDetails lists the drafts and tags naming the version, in the window\'s words, without the main track\'s branch or remote branches', () => {
  const refs = [
    branch('main', 'a1', true),
    branch('worktree-new-pricing-page', 'a1'),
    branch('sam/sale-banner', 'a1'),
    remote('origin/main', 'a1'),
    tag('launch', 'a1'),
    tag('v1.0', 'a1'),
  ];
  const marks = { detached: [{ hash: 'a1', path: '/repo/quiet-river', locked: null }], branches: new Map() };
  const details = (words) =>
    cardDetails({ commit: shown(), agents: [], labels: labelsOf(refs, words, marks), userEmail: null, main: 'refs/heads/main' }, words);

  assert.deepEqual(
    [details(plain).names, details(plain).tags],
    [['Draft: quiet river', 'Draft: new pricing page', 'Draft: sale banner'], ['launch', 'v1.0']],
  );
  assert.deepEqual([details(git).names, details(git).tags], [['quiet-river (detached)', 'worktree-new-pricing-page', 'sam/sale-banner'], ['launch', 'v1.0']]);
});

test('cardDetails lists the checked-out branch when it isn\'t the main track\'s', () => {
  const labels = labelsOf([branch('main', 'z9'), branch('faq-page', 'a1', true)], plain);

  assert.deepEqual(cardDetails({ commit: shown(), agents: [], labels, userEmail: null, main: 'refs/heads/main' }, plain).names, ['Draft: faq page']);
});

test('combinedName reads the draft from git\'s and GitHub\'s merge subjects', () => {
  assert.deepEqual(
    [
      combinedName("Merge branch 'faq-page'"),
      combinedName("Merge branch 'faq-page' into develop"),
      combinedName("Merge remote-tracking branch 'origin/sam/dark-theme'"),
      combinedName('Merge pull request #3 from sam/new-footer'),
      combinedName('Merge pull request #12 from sam/feature/new-footer'),
    ],
    ['faq-page', 'faq-page', 'sam/dark-theme', 'new-footer', 'feature/new-footer'],
  );
});

test('combinedName reads null for near misses', () => {
  const subjects = [
    "Merge branch 'main' of github.com:sam/site",
    "Merge branches 'a' and 'b'",
    "merge branch 'faq-page'",
    "Merge tag 'v1.0'",
    'Merge pull request from sam/new-footer',
    'Merge pull request #3 from new-footer',
    "Merge remote-tracking branch 'origin'",
    "Merge branch 'faq-page' and more",
  ];

  assert.deepEqual(subjects.map(combinedName), subjects.map(() => null));
});

const website = loadFixtures('website');
const refsReply = recorded(website, 'refs');
const { refs, head } = parseRefs(refsReply);
const { commits } = parseLog(website.requests.find((entry) => entry.kind === 'log').reply.data);
const overview = recorded(website, 'worktrees', { full: false }).overview;
const number = new Map(
  [
    'Start the pet insurance site', 'Add the plans page', 'Fix the footer links', 'Redesign the footer', 'Add social links to the footer',
    'Make the footer smaller on phones', 'Update the cat prices', 'Merge pull request #3 from sam/new-footer', 'Add the FAQ page',
    "Merge branch 'faq-page'", 'Add a contact form', 'Add the spring sale banner', 'Shorten the sale text', 'Change the hero text',
    'Try a darker theme', 'Reword the dog plans', 'Add the new pricing page', 'Compare plans in a table', 'Fix a typo on the plans page',
    'Add the dog breed list',
  ].map((subject, index) => [commits.find((commit) => commit.subject === subject).hash, index + 1]),
);
const websiteLayout = (words, versions) =>
  layoutTimeline(
    {
      commits,
      agents: logAgents(commits, parseAgentPatterns(refsReply).patterns),
      refs,
      head,
      originHead: parseOriginHead(refsReply),
      worktrees: parseWorktrees(refsReply),
      root: '/fixtures/website',
      userEmail: parseUserEmail(refsReply),
      unsaved: changesOf(overview, '/fixtures/website', { head: head.hash, count: 2 }),
      expanded: new Set(),
      range: false,
      target: null,
      ...(versions && { versions }),
    },
    words,
  );
const websiteVersions = parseVersions(recorded(website, 'versions'));
const keptNumber = new Map([...websiteVersions].sort((a, b) => a.time - b.time).map(({ hash }, index) => [hash, `k${index + 1}`]));
const numbered = (card) => (card.kind === 'unsaved' ? card.path : keptNumber.get(card.hash) ?? number.get(card.hash));

test('the website fixture\'s main track, combined drafts, side tracks and unsaved cards', () => {
  const timeline = websiteLayout(git);
  const byNumber = (n) => timeline.cards.find((card) => card.hash !== undefined && number.get(card.hash) === n);
  const onTrack = (id) => timeline.cards.filter((card) => card.track === id).map(numbered);

  assert.deepEqual(onTrack('main'), ['/fixtures/website', 16, 14, 11, 10, 8, 7, 3, 2, 1]);
  assert.deepEqual(
    [byNumber(8).combines, byNumber(10).combines],
    [{ name: 'new footer', count: 3, expanded: false }, { name: 'faq page', count: 1, expanded: false }],
  );
  assert.deepEqual(
    timeline.tracks.slice(1).map((track) => ({ name: track.name, column: track.column, start: number.get(track.start), cards: onTrack(track.id) })),
    [
      { name: 'worktree-bright-running-fox', column: 1, start: 16, cards: ['/fixtures/bright-running-fox'] },
      { name: 'worktree-new-pricing-page', column: 2, start: 16, cards: ['/fixtures/new-pricing-page', 18, 17] },
      { name: 'quiet-river (detached)', column: 1, start: 14, cards: [15] },
      { name: 'spring-sale', column: 1, start: 11, cards: [13, 12] },
    ],
  );
  assert.deepEqual(byNumber(12).names, ['sale-banner']);
  assert.deepEqual(timeline.cards.slice(0, 3).map(numbered), ['/fixtures/website', '/fixtures/bright-running-fox', '/fixtures/new-pricing-page']);
  assert.deepEqual([byNumber(19), byNumber(20), timeline.columns], [undefined, undefined, 3]);
});

test('the website fixture\'s cards say who made each version and mark the folder\'s', () => {
  const timeline = websiteLayout(plain);
  const card = (n) => timeline.cards.find((entry) => entry.hash !== undefined && number.get(entry.hash) === n);

  assert.deepEqual(
    [16, 15, 13, 8].map((n) => ({ who: card(n).who, summary: card(n).summary, current: card(n).current })),
    [
      { who: 'Claude', summary: 'Reword the dog plans', current: true },
      { who: 'Codex', summary: 'Try a darker theme', current: false },
      { who: 'Ana Lima', summary: 'Shorten the sale text', current: false },
      { who: 'You', summary: 'Combined Draft: new footer', current: false },
    ],
  );
  assert.deepEqual(
    [timeline.tracks[0].name, card(12).names, card(10).tags, timeline.tracks.map((track) => track.name).slice(1)],
    ['website', ['Draft: sale banner'], ['launch'], ['Draft: bright running fox', 'Draft: new pricing page', 'Draft: quiet river', 'Draft: spring sale']],
  );
});

test('the website fixture\'s versions sit right above their commits, on their folders\' tracks', () => {
  const timeline = websiteLayout(git, websiteVersions);
  const onTrack = (id) => timeline.cards.filter((card) => card.track === id).map(numbered);

  assert.deepEqual(onTrack('main'), ['/fixtures/website', 'k4', 'k2', 16, 'k1', 14, 11, 10, 8, 7, 3, 2, 1]);
  assert.deepEqual(
    timeline.cards.slice(0, 13).map(numbered),
    ['/fixtures/website', '/fixtures/bright-running-fox', '/fixtures/new-pricing-page', 18, 17, 'k5', 'k4', 'k3', 'k2', 16, 15, 'k1', 14],
  );
  assert.deepEqual(
    timeline.tracks.slice(1).map((track) => ({ name: track.name, column: track.column, start: number.get(track.start), cards: onTrack(track.id) })),
    [
      { name: 'worktree-bright-running-fox', column: 1, start: 16, cards: ['/fixtures/bright-running-fox', 'k5', 'k3'] },
      { name: 'worktree-new-pricing-page', column: 2, start: 16, cards: ['/fixtures/new-pricing-page', 18, 17] },
      { name: 'quiet-river (detached)', column: 1, start: 14, cards: [15] },
      { name: 'spring-sale', column: 1, start: 11, cards: [13, 12] },
    ],
  );
});

test('the website fixture\'s version cards say who made each, what changed, and what it compares with', () => {
  const kept = websiteLayout(plain, websiteVersions).cards.filter((card) => card.kind === 'kept');
  const compared = (hash) => keptNumber.get(hash) ?? number.get(hash);

  assert.deepEqual(
    kept.map((card) => ({ card: numbered(card), who: card.who, summary: card.summary, compareWith: compared(card.compareWith), trigger: card.trigger })),
    [
      { card: 'k5', who: 'Claude', summary: '49 images added and 4 other files changed', compareWith: 'k3', trigger: 'turn' },
      { card: 'k4', who: 'Heres', summary: 'plans.html changed', compareWith: 'k2', trigger: 'continuing' },
      { card: 'k3', who: 'Claude', summary: 'gallery.html added', compareWith: 16, trigger: 'turn' },
      { card: 'k2', who: 'Heres', summary: 'notes added', compareWith: 16, trigger: 'settled' },
      { card: 'k1', who: 'Claude', summary: 'plans.html changed', compareWith: 14, trigger: 'turn' },
    ],
  );
});

test('the website fixture\'s layout without versions is the layout with none', () => {
  assert.deepEqual(websiteLayout(plain, []), websiteLayout(plain));
});

const folder = loadFixtures('folder');
const folderRefs = recorded(folder, 'refs');
const folderRoot = recorded(folder, 'repoInfo').root;
const folderVersions = parseVersions(recorded(folder, 'versions'));
const folderLayout = (words, { versions = folderVersions, count = statusCount(recorded(folder, 'uncommitted')) } = {}) => {
  const folderHead = parseRefs(folderRefs).head;
  return layoutTimeline(
    {
      commits: [],
      agents: [],
      refs: [],
      head: folderHead,
      originHead: parseOriginHead(folderRefs),
      worktrees: parseWorktrees(folderRefs),
      root: folderRoot,
      userEmail: parseUserEmail(folderRefs),
      unsaved: changesOf(null, folderRoot, { head: folderHead.hash, count }),
      expanded: new Set(),
      range: false,
      target: null,
      versions,
    },
    words,
  );
};

test('the folder fixture\'s history shows its unsaved card, then its versions newest first, on one track named after the folder', () => {
  const timeline = folderLayout(plain);

  assert.deepEqual(
    [timeline.tracks.map(({ id, name, column }) => ({ id, name, column })), timeline.columns],
    [[{ id: 'main', name: 'The Lighthouse', column: 0 }], 1],
  );
  assert.deepEqual(
    timeline.cards.map((card) => ({ kind: card.kind, row: card.row, track: card.track, who: card.who, summary: card.summary, trigger: card.trigger })),
    [
      { kind: 'unsaved', row: 0, track: 'main', who: undefined, summary: undefined, trigger: undefined },
      { kind: 'kept', row: 1, track: 'main', who: 'Heres', summary: '02-the-storm changed and lighthouse replaced', trigger: 'settled' },
      { kind: 'kept', row: 2, track: 'main', who: 'Claude', summary: '01-the-keeper and 02-the-storm changed', trigger: 'turn' },
      { kind: 'kept', row: 3, track: 'main', who: 'Heres', summary: '01-the-keeper and notes changed', trigger: 'settled' },
      { kind: 'kept', row: 4, track: 'main', who: 'Heres', summary: '01-the-keeper and notes added and lighthouse added', trigger: 'opened' },
    ],
  );
});

test('the folder fixture\'s versions each compare with the one before, the first with the empty tree', () => {
  const kept = folderLayout(git).cards.filter((card) => card.kind === 'kept');

  assert.deepEqual(kept.map((card) => card.compareWith), [...kept.slice(1).map((card) => card.hash), 'empty']);
});

test('a folder\'s history without changes since its only version shows that version\'s card alone', () => {
  const first = folderVersions.at(-1);
  const timeline = folderLayout(git, { versions: [first], count: 0 });

  assert.deepEqual(
    [timeline.tracks.map(({ name }) => name), timeline.cards.map(({ kind, hash, row }) => ({ kind, hash, row }))],
    [['HEAD'], [{ kind: 'kept', hash: first.hash, row: 0 }]],
  );
});

test('an online track\'s note says what it is in the window\'s words, naming Get Latest only while that tool is on, and other tracks have none', () => {
  const online = { kind: 'online', ref: 'refs/remotes/origin/main' };
  const draft = { kind: 'onlineDraft', ref: 'refs/remotes/origin/claude/gallery-page-b306uy' };

  assert.deepEqual(
    [trackNote(online, { getLatest: true }, plain), trackNote(online, { getLatest: false }, plain), trackNote(draft, { getLatest: true }, plain)],
    [
      "Versions in the online copy that aren't in this folder yet. Get Latest brings them in.",
      "Versions in the online copy that aren't in this folder yet.",
      "A draft in the online copy, origin/claude/gallery-page-b306uy. It isn't in a folder on this Mac.",
    ],
  );
  assert.match(trackNote(online, { getLatest: false }, git), /origin\/main/);
  assert.equal(trackNote({ kind: 'draft', ref: 'refs/heads/feature' }, { getLatest: true }, plain), null);
});
