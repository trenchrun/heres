/** Decisions about switching and creating branches: the switcher's rows and their actions, a new branch's name, and the notice a switch ends with. */

import { shortHash } from './format.js';
import { worktreeMarks } from './labels.js';
import { pullBlocker, pullNotice } from './sync.js';

/** @typedef {{ branch: string, tip: string } | { remote: string, tip: string } | { create: string, start: string }} SwitchTarget */
/** @typedef {{ kind: 'switch', target: SwitchTarget, pull: boolean, upstream?: string } | { kind: 'showWorktree', path: string }} BranchAction */
/** @typedef {{ kind: 'local', ref: string, name: string, current: boolean, upstream: string|null, ahead: number|null, behind: number|null,
               gone: boolean, worktreePath: string|null, action: BranchAction|null, pull: { label: string, action: BranchAction }|null,
               reason: string|null } |
              { kind: 'remote', ref: string, name: string, localName: string|null, action: BranchAction|null, reason: string|null }} BranchRow */

/** The popover's local and remote rows, and each row's action, or the reason it has none; `tracks` is null until it loads, `busy` a running action's reason. */
export function branchRows({ refs, head, upstreams, tracks, remotes, worktrees, root, busy }) {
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
    return withBusy({ ...row, ...localActions(row, ref, upstream !== null && names.has(upstream)) }, busy);
  });
  const remote = refs
    .filter((ref) => ref.kind === 'remote' && !tracked.has(ref.name))
    .sort(byName)
    .map((ref) => {
      const localName = localNameOf(ref.name, remotes);
      let reason = null;
      if (localName === null) reason = `${ref.short} isn't a branch of a configured remote.`;
      else if (names.has(`refs/heads/${localName}`)) reason = `A local branch ${localName} already exists.`;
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
export function branchNameProblem(name, refs) {
  if (name === '') return '';
  if (name.startsWith('-')) return "Branch names can't start with “-”.";
  if (name === '@' || name === 'HEAD') return `“${name}” can't be a branch name.`;
  if (name.includes(' ')) return "Branch names can't contain spaces.";
  if (/[\x00-\x1f\x7f]/.test(name)) return "Branch names can't contain control characters.";
  const reserved = [...name].find((char) => '~^:?*[\\'.includes(char));
  if (reserved !== undefined) return `Branch names can't contain “${reserved}”.`;
  const sequence = ['..', '@{', '//'].find((candidate) => name.includes(candidate));
  if (sequence !== undefined) return `Branch names can't contain “${sequence}”.`;
  if (name.startsWith('/') || name.endsWith('/')) return "Branch names can't start or end with “/”.";
  if (name.endsWith('.')) return "Branch names can't end with “.”.";
  const parts = name.split('/');
  if (parts.some((part) => part.startsWith('.'))) return 'No part of a branch name can start with “.”.';
  if (parts.some((part) => part.endsWith('.lock'))) return 'No part of a branch name can end with “.lock”.';
  const branches = refs.filter((ref) => ref.kind === 'branch').map((ref) => ref.short);
  if (branches.includes(name)) return `A branch named ${name} already exists.`;
  // git keeps each branch as a file under refs/heads/, so a branch can't also be a folder of others
  const inside = branches.find((branch) => branch.startsWith(`${name}/`));
  if (inside !== undefined) return `${name} is a folder of branches, such as ${inside}.`;
  const holder = branches.find((branch) => name.startsWith(`${branch}/`));
  if (holder !== undefined) return `The branch ${holder} exists, so it can't be a folder of branches.`;
  return null;
}

/** How the New Branch dialog names its start: the branch at HEAD, else the commit's short hash and subject. */
export function newBranchStart({ hash, subject, head }) {
  if (head.ref !== null && head.hash === hash) return { hash, text: shortName(head.ref) };
  return { hash, text: subject === '' ? shortHash(hash) : `${shortHash(hash)} ${subject}` };
}

/** The New Branch dialog's Create button, the message under the name (the name's problem, git's failure, then the busy reason) and whether it's editable. */
export function newBranchForm({ name, refs, busy, creating, error }) {
  if (creating) return { enabled: false, label: 'Creating…', message: null, editable: false };
  const problem = branchNameProblem(name, refs);
  let message = null;
  if (problem) message = { kind: 'problem', text: problem };
  else if (error !== null) message = { kind: 'failure', text: error };
  else if (busy !== null) message = { kind: 'busy', text: busy };
  return { enabled: problem === null && busy === null, label: 'Create', message, editable: true };
}

/** The notice and banner text for a switch's reply; `upstream` is set when it pulled, `after` is HEAD after the reload (null if that failed). */
export function switchNotice({ target, upstream, reply, after, carried }) {
  const name = shortName(reply.branch);
  const parts = [];
  const messages = [];
  if ('remote' in target) parts.push(`Checked out ${name} as a new branch tracking ${shortName(target.remote)}.`);
  else if ('create' in target) parts.push(`Created ${name} at ${shortHash(target.start)} and switched to it.`);
  else parts.push(`Switched to ${name}.`);
  if (carried && reply.stash === undefined) parts.push('Your uncommitted changes came along.');
  if (reply.hookError !== undefined) {
    parts.push('The post-checkout hook failed.');
    messages.push(reply.hookError);
  }
  if (reply.pullError !== undefined) {
    parts.push('The pull failed.');
    messages.push(reply.pullError);
  } else if (upstream !== null && after !== null) {
    parts.push(pullNotice({ branch: name, upstream, before: target.tip, after }));
  }
  if (reply.stash?.restored === true) parts.push('Brought your changes.');
  if (reply.stash?.restored === false) {
    parts.push(`Your changes didn't apply cleanly: the stash “${reply.stash.name}” keeps them, and conflicted files show in Uncommitted.`);
    messages.push(reply.stash.message);
  }
  return { text: parts.join(' '), failure: messages.length > 0, banner: messages.length === 0 ? null : messages.join('\n\n') };
}

// a branch in another worktree can't be checked out here; Switch and Pull follows Pull's rule, so it needs the counts
function localActions(row, ref, tracking) {
  if (row.current) return { action: null, pull: null, reason: null };
  if (row.worktreePath !== null) return { action: { kind: 'showWorktree', path: row.worktreePath }, pull: null, reason: null };
  const target = { branch: ref.name, tip: ref.hash };
  const action = { kind: 'switch', target, pull: false };
  if (!tracking || row.ahead === null) return { action, pull: null, reason: null };
  const { name: branch, upstream, ahead, behind } = row;
  if (pullBlocker({ kind: 'tracking', branch, upstream, ahead, behind }) !== null) return { action, pull: null, reason: null };
  const label = behind > 0 ? `Switch and Pull ↓${behind}` : 'Switch and Pull';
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
