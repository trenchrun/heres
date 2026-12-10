/** Decisions about switching and creating branches: the switcher's rows and their actions, a new branch's name, and the notice a switch ends with. */

import { shortHash } from './format.js';
import { worktreeMarks } from './labels.js';
import { pullBlocker, pullNotice } from './sync.js';
import { fill } from './words.js';

/** @typedef {{ branch: string, tip: string } | { remote: string, tip: string } | { create: string, start: string }} SwitchTarget */
/** @typedef {{ kind: 'switch', target: SwitchTarget, pull: boolean, upstream?: string } | { kind: 'showWorktree', path: string }} BranchAction */
/** @typedef {{ kind: 'local', ref: string, name: string, current: boolean, upstream: string|null, ahead: number|null, behind: number|null,
               gone: boolean, worktreePath: string|null, action: BranchAction|null, pull: { label: string, action: BranchAction }|null,
               reason: string|null } |
              { kind: 'remote', ref: string, name: string, localName: string|null, action: BranchAction|null, reason: string|null }} BranchRow */

/** The popover's local and remote rows, and each row's action, or the reason it has none; `tracks` is null until it loads, `busy` a running action's reason. */
export function branchRows({ refs, head, upstreams, tracks, remotes, worktrees, root, busy }, words) {
  const names = new Set(refs.map((ref) => ref.name));
  const tracked = new Set(upstreams.values());
  const checkedOut = worktreeMarks(worktrees, root).branches;
  const byName = (a, b) => compareNames(a.short, b.short);
  const branches = refs.filter((ref) => ref.kind === 'branch').sort(byName);
  const current = branches.filter((ref) => ref.name === head.ref);
  const local = [...current, ...branches.filter((ref) => ref.name !== head.ref)].map((ref) => {
    const upstream = upstreams.get(ref.name) ?? null;
    const counts = tracks?.get(ref.name) ?? null;
    const row = {
      kind: 'local',
      ref: ref.name,
      name: ref.short,
      current: ref.name === head.ref,
      upstream: upstream === null ? null : shortName(upstream),
      ahead: counts?.ahead ?? null,
      behind: counts?.behind ?? null,
      gone: upstream !== null && !names.has(upstream),
      worktreePath: checkedOut.get(ref.name)?.path ?? null,
    };
    return withBusy({ ...row, ...localActions(row, ref, upstream !== null && names.has(upstream), words) }, busy);
  });
  const remote = refs
    .filter((ref) => ref.kind === 'remote' && !tracked.has(ref.name))
    .sort(byName)
    .map((ref) => {
      const localName = localNameOf(ref.name, remotes);
      let reason = null;
      if (localName === null) reason = fill(words.branches.notOfRemote, { name: ref.short });
      else if (names.has(`refs/heads/${localName}`)) reason = fill(words.branches.localExists, { name: localName });
      const action = reason === null ? { kind: 'switch', target: { remote: ref.name, tip: ref.hash }, pull: false } : null;
      return withBusy({ kind: 'remote', ref: ref.name, name: ref.short, localName, action, reason }, busy);
    });
  return { local, remote };
}

/** The rows whose name contains the query, case and surrounding spaces ignored. */
export function filterRows(rows, query) {
  const needle = query.trim().toLowerCase();
  return rows.filter((row) => row.name.toLowerCase().includes(needle));
}

/** The row a branch label's menu acts on: the branch's own row, or for a remote branch a local branch tracks, that local row; null for tags. */
export function labelRow(ref, { local, remote }) {
  const own = [...local, ...remote].find((row) => row.ref === ref);
  if (own !== undefined || !ref.startsWith('refs/remotes/')) return own ?? null;
  // branchRows lists only the remote branches no local branch tracks, so this one has a tracking local row
  return local.find((row) => row.upstream === shortName(ref)) ?? null;
}

/** A remote branch's local name: the ref without `refs/remotes/<remote>/` for the longest remote that prefixes it, or null. */
export function localNameOf(remoteRef, remotes) {
  const prefixes = remotes.map((remote) => `refs/remotes/${remote}/`).filter((prefix) => remoteRef.startsWith(prefix) && remoteRef.length > prefix.length);
  if (prefixes.length === 0) return null;
  const longest = prefixes.reduce((a, b) => (b.length > a.length ? b : a));
  return remoteRef.slice(longest.length);
}

/** Why a new branch can't take this name, or null: empty (an empty problem, shown as no message), against git's branch-name rules, or taken. */
export function branchNameProblem(name, refs, words) {
  const texts = words.branchName;
  if (name === '') return '';
  if (name.startsWith('-')) return texts.dash;
  if (name === '@' || name === 'HEAD') return fill(texts.reserved, { name });
  if (name.includes(' ')) return texts.spaces;
  if (/[\x00-\x1f\x7f]/.test(name)) return texts.control;
  const reserved = [...name].find((char) => '~^:?*[\\'.includes(char));
  if (reserved !== undefined) return fill(texts.contains, { text: reserved });
  const sequence = ['..', '@{', '//'].find((candidate) => name.includes(candidate));
  if (sequence !== undefined) return fill(texts.contains, { text: sequence });
  if (name.startsWith('/') || name.endsWith('/')) return texts.slash;
  if (name.endsWith('.')) return texts.dot;
  const parts = name.split('/');
  if (parts.some((part) => part.startsWith('.'))) return texts.dotPart;
  if (parts.some((part) => part.endsWith('.lock'))) return texts.lockPart;
  const branches = refs.filter((ref) => ref.kind === 'branch').map((ref) => ref.short);
  if (branches.includes(name)) return fill(texts.taken, { name });
  // git keeps each branch as a file under refs/heads/, so a branch can't also be a folder of others
  const inside = branches.find((branch) => branch.startsWith(`${name}/`));
  if (inside !== undefined) return fill(texts.folder, { name, inside });
  const holder = branches.find((branch) => name.startsWith(`${branch}/`));
  if (holder !== undefined) return fill(texts.holder, { holder });
  return null;
}

/** How the New Branch dialog names its start: the branch at HEAD, else the commit's short hash and subject. */
export function newBranchStart({ hash, subject, head }) {
  if (head.ref !== null && head.hash === hash) return { hash, text: shortName(head.ref) };
  return { hash, text: subject === '' ? shortHash(hash) : `${shortHash(hash)} ${subject}` };
}

/** The New Branch dialog's Create button, the message under the name (the name's problem, git's failure, then the busy reason) and whether it's editable. */
export function newBranchForm({ name, refs, busy, creating, error }, words) {
  if (creating) return { enabled: false, label: 'Creating…', message: null, editable: false };
  const problem = branchNameProblem(name, refs, words);
  let message = null;
  if (problem) message = { kind: 'problem', text: problem };
  else if (error !== null) message = { kind: 'failure', text: error };
  else if (busy !== null) message = { kind: 'busy', text: busy };
  return { enabled: problem === null && busy === null, label: 'Create', message, editable: true };
}

/** The notice and banner text for a switch's reply; `upstream` is set when it pulled, `after` is HEAD after the reload (null if that failed). */
export function switchNotice({ target, upstream, reply, after, carried }, words) {
  const texts = words.branches;
  const name = shortName(reply.branch);
  const parts = [];
  const messages = [];
  if ('remote' in target) parts.push(fill(texts.checkedOutAs, { name, remote: shortName(target.remote) }));
  else if ('create' in target) parts.push(fill(texts.createdAndSwitched, { name, version: shortHash(target.start) }));
  else parts.push(`Switched to ${name}.`);
  if (carried && reply.stash === undefined) parts.push(texts.carried);
  if (reply.hookError !== undefined) {
    parts.push(texts.hookFailed);
    messages.push(reply.hookError);
  }
  if (reply.pullError !== undefined) {
    parts.push(texts.pullFailed);
    messages.push(reply.pullError);
  } else if (upstream !== null && after !== null) {
    parts.push(pullNotice({ branch: name, upstream, before: target.tip, after }, words));
  }
  if (reply.stash?.restored === true) parts.push('Brought your changes.');
  if (reply.stash?.restored === false) {
    parts.push(fill(texts.stashKept, { name: reply.stash.name }));
    messages.push(reply.stash.message);
  }
  return { text: parts.join(' '), failure: messages.length > 0, banner: messages.length === 0 ? null : messages.join('\n\n') };
}

// a branch in another worktree can't be checked out here; Switch and Pull follows Pull's rule, so it needs the counts
function localActions(row, ref, tracking, words) {
  if (row.current) return { action: null, pull: null, reason: null };
  if (row.worktreePath !== null) return { action: { kind: 'showWorktree', path: row.worktreePath }, pull: null, reason: null };
  const target = { branch: ref.name, tip: ref.hash };
  const action = { kind: 'switch', target, pull: false };
  if (!tracking || row.ahead === null) return { action, pull: null, reason: null };
  const { name: branch, upstream, ahead, behind } = row;
  if (pullBlocker({ kind: 'tracking', branch, upstream, ahead, behind }, words) !== null) return { action, pull: null, reason: null };
  const label = behind > 0 ? fill(words.branches.switchAndPullBehind, { count: behind }) : words.branches.switchAndPull;
  return { action, pull: { label, action: { kind: 'switch', target, pull: true, upstream } }, reason: null };
}

function withBusy(row, busy) {
  if (busy === null || row.action === null) return row;
  return { ...row, action: null, ...(row.kind === 'local' ? { pull: null } : {}), reason: busy };
}

function compareNames(a, b) {
  const [lowerA, lowerB] = [a.toLowerCase(), b.toLowerCase()];
  if (lowerA !== lowerB) return lowerA < lowerB ? -1 : 1;
  return a < b ? -1 : a > b ? 1 : 0;
}

function shortName(name) {
  return name.replace(/^refs\/(heads|remotes)\//, '');
}
