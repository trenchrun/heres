import { test } from 'node:test';
import assert from 'node:assert/strict';
import { branchRows, filterRows, labelRow, localNameOf, switchNotice } from '../js/branches.js';
import { parseRefs, parseRemotes, parseTracks, parseUpstreams, parseWorktrees } from '../js/parse.js';
import { loadFixtures, recorded } from './helpers.js';

const scripted = loadFixtures();
const refsReply = recorded(scripted, 'refs');
const { refs, head } = parseRefs(refsReply);
const facts = {
  refs,
  head,
  upstreams: parseUpstreams(refsReply),
  tracks: parseTracks(recorded(scripted, 'tracks')),
  remotes: parseRemotes(refsReply),
  worktrees: parseWorktrees(refsReply),
  root: recorded(scripted, 'repoInfo').root,
  busy: null,
};
const tipOf = (name) => refs.find((ref) => ref.name === name).hash;
const switchTo = (branch) => ({ kind: 'switch', target: { branch, tip: tipOf(branch) }, pull: false });
const row = (rows, name) => rows.find((candidate) => candidate.name === name);
const BUSY = 'A fetch is running.';

function branchRef(name, hash = 'a'.repeat(40)) {
  const kind = name.startsWith('refs/heads/') ? 'branch' : 'remote';
  return { name, short: name.replace(/^refs\/(heads|remotes)\//, ''), kind, hash, current: false };
}

test('branchRows lists the checked-out branch first, then the other local branches by name', () => {
  const { local } = branchRows(facts);

  assert.deepEqual(
    local.map(({ name }) => name),
    ['main', 'abandoned', 'b', 'c', 'd', 'feature/a', 'squashed', 'x', 'y', 'z'],
  );
});

test('branchRows orders branches by name ignoring case', () => {
  const names = ['refs/heads/Zeta', 'refs/heads/alpha', 'refs/heads/Beta', 'refs/heads/main'];
  const detached = { hash: 'a'.repeat(40), ref: null };
  const { local } = branchRows({ ...facts, refs: names.map((name) => branchRef(name)), head: detached, upstreams: new Map(), worktrees: [] });

  assert.deepEqual(
    local.map(({ name }) => name),
    ['alpha', 'Beta', 'main', 'Zeta'],
  );
});

test('branchRows marks the checked-out branch current, with its counts and no action', () => {
  assert.deepEqual(row(branchRows(facts).local, 'main'), {
    kind: 'local',
    ref: 'refs/heads/main',
    name: 'main',
    current: true,
    upstream: 'origin/main',
    ahead: 4,
    behind: 0,
    gone: false,
    worktreePath: null,
    action: null,
    pull: null,
    reason: null,
  });
});

test('branchRows gives a branch behind its upstream a switch and a Switch and Pull with the behind count', () => {
  assert.deepEqual(row(branchRows(facts).local, 'b'), {
    kind: 'local',
    ref: 'refs/heads/b',
    name: 'b',
    current: false,
    upstream: 'origin/b',
    ahead: 0,
    behind: 3,
    gone: false,
    worktreePath: null,
    action: switchTo('refs/heads/b'),
    pull: {
      label: 'Switch and Pull ↓3',
      action: { kind: 'switch', target: { branch: 'refs/heads/b', tip: tipOf('refs/heads/b') }, pull: true, upstream: 'origin/b' },
    },
    reason: null,
  });
});

test('branchRows labels Switch and Pull without a count for a branch level with its upstream', () => {
  const tracks = new Map([...facts.tracks, ['refs/heads/b', { ahead: 0, behind: 0, gone: false }]]);

  assert.equal(row(branchRows({ ...facts, tracks }).local, 'b').pull.label, 'Switch and Pull');
});

test('branchRows marks a branch whose upstream is gone, without Switch and Pull', () => {
  const abandoned = row(branchRows(facts).local, 'abandoned');

  assert.deepEqual(
    { upstream: abandoned.upstream, gone: abandoned.gone, action: abandoned.action, pull: abandoned.pull },
    { upstream: 'origin/abandoned', gone: true, action: switchTo('refs/heads/abandoned'), pull: null },
  );
});

test('branchRows gives no Switch and Pull to a branch that has diverged from its upstream', () => {
  const tracks = new Map([...facts.tracks, ['refs/heads/b', { ahead: 1, behind: 3, gone: false }]]);
  const b = row(branchRows({ ...facts, tracks }).local, 'b');

  assert.deepEqual({ ahead: b.ahead, behind: b.behind, pull: b.pull }, { ahead: 1, behind: 3, pull: null });
});

test('branchRows gives no Switch and Pull to a branch without an upstream', () => {
  const c = row(branchRows(facts).local, 'c');

  assert.deepEqual({ upstream: c.upstream, action: c.action, pull: c.pull }, { upstream: null, action: switchTo('refs/heads/c'), pull: null });
});

test('branchRows leaves the counts unknown and offers no Switch and Pull until the tracks load', () => {
  const { local } = branchRows({ ...facts, tracks: null });
  const b = row(local, 'b');

  assert.deepEqual(
    { ahead: b.ahead, behind: b.behind, pull: b.pull, action: b.action, anyPull: local.some((entry) => entry.pull !== null) },
    { ahead: null, behind: null, pull: null, action: switchTo('refs/heads/b'), anyPull: false },
  );
});

test('branchRows shows the worktree of a branch checked out in another worktree in place of switching to it', () => {
  const { local } = branchRows(facts);
  const checkedOut = local.filter((entry) => entry.worktreePath !== null);

  assert.deepEqual(
    checkedOut.map(({ name, worktreePath, action, pull }) => ({ name, worktreePath, action, pull })),
    ['squashed', 'x', 'y', 'z'].map((name) => ({
      name,
      worktreePath: `/fixtures/${name}`,
      action: { kind: 'showWorktree', path: `/fixtures/${name}` },
      pull: null,
    })),
  );
});

test('branchRows lists the remote branches no local branch tracks, checking each out as a new local branch', () => {
  assert.deepEqual(branchRows(facts).remote, [
    {
      kind: 'remote',
      ref: 'refs/remotes/origin/remote-only',
      name: 'origin/remote-only',
      localName: 'remote-only',
      action: { kind: 'switch', target: { remote: 'refs/remotes/origin/remote-only', tip: tipOf('refs/remotes/origin/remote-only') }, pull: false },
      reason: null,
    },
  ]);
});

test('branchRows disables a remote branch whose local name is taken, saying so', () => {
  const taken = branchRows({ ...facts, refs: [...refs, branchRef('refs/heads/remote-only')] }).remote;

  assert.deepEqual(
    taken.map(({ name, action, reason }) => ({ name, action, reason })),
    [{ name: 'origin/remote-only', action: null, reason: 'A local branch remote-only already exists.' }],
  );
});

test('branchRows disables a remote branch of no configured remote, saying so', () => {
  const { remote } = branchRows({ ...facts, refs: [...refs, branchRef('refs/remotes/old/topic')] });

  assert.deepEqual(row(remote, 'old/topic'), {
    kind: 'remote',
    ref: 'refs/remotes/old/topic',
    name: 'old/topic',
    localName: null,
    action: null,
    reason: "old/topic isn't a branch of a configured remote.",
  });
});

test('branchRows orders the remote branches by name ignoring case', () => {
  const extra = ['refs/remotes/origin/Zeta', 'refs/remotes/origin/alpha'].map((name) => branchRef(name));

  assert.deepEqual(
    branchRows({ ...facts, refs: [...refs, ...extra] }).remote.map(({ name }) => name),
    ['origin/alpha', 'origin/remote-only', 'origin/Zeta'],
  );
});

test('branchRows marks no branch current for a detached HEAD, so every branch not in another worktree switches', () => {
  const detached = { hash: head.hash, ref: null };
  const { local } = branchRows({ ...facts, head: detached, refs: refs.map((ref) => ({ ...ref, current: false })) });
  const main = row(local, 'main');

  assert.deepEqual(
    { current: local.filter((entry) => entry.current).length, first: local[0].name, action: main.action, pull: main.pull?.label },
    { current: 0, first: 'abandoned', action: switchTo('refs/heads/main'), pull: 'Switch and Pull' },
  );
});

test('branchRows takes every action away while another action runs, giving its reason', () => {
  const { local, remote } = branchRows({ ...facts, busy: BUSY });

  assert.deepEqual(
    [...local, ...remote].map(({ name, action, pull = null, reason }) => ({ name, action, pull, reason })),
    [
      { name: 'main', action: null, pull: null, reason: null },
      ...['abandoned', 'b', 'c', 'd', 'feature/a', 'squashed', 'x', 'y', 'z', 'origin/remote-only'].map((name) => ({
        name,
        action: null,
        pull: null,
        reason: BUSY,
      })),
    ],
  );
});

test('branchRows keeps a disabled row\'s own reason while another action runs', () => {
  const { remote } = branchRows({ ...facts, refs: [...refs, branchRef('refs/heads/remote-only')], busy: BUSY });

  assert.equal(remote[0].reason, 'A local branch remote-only already exists.');
});

test('filterRows keeps the rows whose name contains the query, ignoring case and surrounding spaces', () => {
  const { local, remote } = branchRows(facts);

  assert.deepEqual(
    [filterRows(local, 'FEATURE'), filterRows(local, ' x '), filterRows(remote, 'Only')].map((rows) => rows.map(({ name }) => name)),
    [['feature/a'], ['x'], ['origin/remote-only']],
  );
});

test('filterRows keeps every row for an empty query and none when nothing matches', () => {
  const { local } = branchRows(facts);

  assert.deepEqual([filterRows(local, '').length, filterRows(local, 'nothing like it').length], [local.length, 0]);
});

test('labelRow gives a local branch\'s label its own row', () => {
  const rows = branchRows(facts);

  assert.equal(labelRow('refs/heads/b', rows), row(rows.local, 'b'));
});

test('labelRow gives an untracked remote branch\'s label its remote row', () => {
  const rows = branchRows(facts);

  assert.equal(labelRow('refs/remotes/origin/remote-only', rows), row(rows.remote, 'origin/remote-only'));
});

test('labelRow gives a tracked remote branch\'s label the row of the local branch that tracks it', () => {
  const rows = branchRows(facts);

  assert.deepEqual(
    [labelRow('refs/remotes/origin/b', rows), labelRow('refs/remotes/origin/main', rows)],
    [row(rows.local, 'b'), row(rows.local, 'main')],
  );
});

test('labelRow gives a tag\'s label no row', () => {
  assert.equal(labelRow('refs/tags/v0.1', branchRows(facts)), null);
});

test('localNameOf strips the longest configured remote that prefixes the ref, including one whose name has a slash', () => {
  const remotes = ['origin', 'team', 'team/upstream'];

  assert.deepEqual(
    [
      localNameOf('refs/remotes/origin/feature/x', remotes),
      localNameOf('refs/remotes/team/upstream/fix', remotes),
      localNameOf('refs/remotes/team/fix', remotes),
    ],
    ['feature/x', 'fix', 'fix'],
  );
});

test('localNameOf is null when no configured remote prefixes the ref', () => {
  assert.deepEqual(
    [localNameOf('refs/remotes/old/topic', ['origin']), localNameOf('refs/remotes/originals/topic', ['origin'])],
    [null, null],
  );
});

const bTip = tipOf('refs/heads/b');
const pulledTip = tipOf('refs/heads/main');
const toB = { branch: 'refs/heads/b', tip: bTip };
const switched = { switched: true, branch: 'refs/heads/b' };
const notice = (fields) => switchNotice({ target: toB, upstream: null, reply: switched, after: bTip, carried: false, ...fields });
const KEPT_MESSAGE = 'CONFLICT (content): Merge conflict in src/app/main.txt\nThe stash entry is kept in case you need it again.';
const PULL_ERROR = "fatal: unable to access 'https://git.example.com/heres.git/': Could not resolve host: git.example.com";
const HOOK_ERROR = 'post-checkout: git-lfs was not found on your path.\nRemove .git/hooks/post-checkout to stop running it.';

test('switchNotice says which branch it switched to', () => {
  assert.deepEqual(notice({}), { text: 'Switched to b.', failure: false, banner: null });
});

test('switchNotice says the uncommitted changes came along when there were some and no stash', () => {
  assert.equal(notice({ carried: true }).text, 'Switched to b. Your uncommitted changes came along.');
});

test('switchNotice names the remote branch a checked-out branch tracks', () => {
  const target = { remote: 'refs/remotes/origin/remote-only', tip: tipOf('refs/remotes/origin/remote-only') };

  assert.deepEqual(notice({ target, reply: { switched: true, branch: 'refs/heads/remote-only' } }), {
    text: 'Checked out remote-only as a new branch tracking origin/remote-only.',
    failure: false,
    banner: null,
  });
});

test('switchNotice names a new branch and the short hash it starts at', () => {
  const target = { create: 'topic', start: bTip };

  assert.equal(notice({ target, reply: { switched: true, branch: 'refs/heads/topic' } }).text, `Created topic at ${bTip.slice(0, 8)} and switched to it.`);
});

test('switchNotice adds how a pull moved the branch, from its tip to HEAD after the reload', () => {
  assert.equal(
    notice({ upstream: 'origin/b', after: pulledTip }).text,
    `Switched to b. Pulled origin/b: b moved from ${bTip.slice(0, 8)} to ${pulledTip.slice(0, 8)}.`,
  );
});

test('switchNotice says a pull that didn\'t move the branch found it up to date', () => {
  assert.equal(notice({ upstream: 'origin/b' }).text, 'Switched to b. b was already up to date with origin/b.');
});

test('switchNotice leaves out how a pull moved the branch when HEAD after it is unknown', () => {
  assert.equal(notice({ upstream: 'origin/b', after: null }).text, 'Switched to b.');
});

test('switchNotice says the changes came over through the stash, not that they came along', () => {
  assert.deepEqual(notice({ carried: true, reply: { ...switched, stash: { restored: true } } }), {
    text: 'Switched to b. Brought your changes.',
    failure: false,
    banner: null,
  });
});

test('switchNotice names the stash that keeps changes that didn\'t apply cleanly, with git\'s message in the banner', () => {
  const reply = { ...switched, stash: { restored: false, name: 'stash@{0}', message: KEPT_MESSAGE } };

  assert.deepEqual(notice({ carried: true, reply }), {
    text: "Switched to b. Your changes didn't apply cleanly: the stash “stash@{0}” keeps them, and conflicted files show in Uncommitted.",
    failure: true,
    banner: KEPT_MESSAGE,
  });
});

test('switchNotice reports a failed pull after the switch, with git\'s message in the banner', () => {
  assert.deepEqual(notice({ upstream: 'origin/b', reply: { ...switched, pullError: PULL_ERROR } }), {
    text: 'Switched to b. The pull failed.',
    failure: true,
    banner: PULL_ERROR,
  });
});

test('switchNotice reports a failed post-checkout hook after the switch, with its message in the banner', () => {
  assert.deepEqual(notice({ reply: { ...switched, hookError: HOOK_ERROR } }), {
    text: 'Switched to b. The post-checkout hook failed.',
    failure: true,
    banner: HOOK_ERROR,
  });
});

test('switchNotice reports the hook, the pull and the stash in the order they ran, joining their messages', () => {
  const reply = { ...switched, hookError: HOOK_ERROR, pullError: PULL_ERROR, stash: { restored: false, name: 'stash@{1}', message: KEPT_MESSAGE } };

  assert.deepEqual(notice({ upstream: 'origin/b', reply }), {
    text:
      'Switched to b. The post-checkout hook failed. The pull failed. ' +
      "Your changes didn't apply cleanly: the stash “stash@{1}” keeps them, and conflicted files show in Uncommitted.",
    failure: true,
    banner: `${HOOK_ERROR}\n\n${PULL_ERROR}\n\n${KEPT_MESSAGE}`,
  });
});

test('switchNotice combines a pull and brought changes', () => {
  assert.deepEqual(notice({ upstream: 'origin/b', after: pulledTip, reply: { ...switched, stash: { restored: true } } }), {
    text: `Switched to b. Pulled origin/b: b moved from ${bTip.slice(0, 8)} to ${pulledTip.slice(0, 8)}. Brought your changes.`,
    failure: false,
    banner: null,
  });
});
