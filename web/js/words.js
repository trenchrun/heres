/** The window's two vocabularies, git terms and plain words, and filling their texts. */

/** @typedef {string | { one: string, other: string }} Text */

/** The texts that differ by the Words tool, by its id: both hold the same groups and keys, a group per module or view that shows them. */
export const WORDS = {
  gitTerms: {
    panes: { log: 'Commits', details: 'Commit details', diff: 'Diff' },
    uncommitted: {
      toggle: 'Uncommitted',
      changes: 'Uncommitted changes',
      none: 'No uncommitted changes',
      count: { one: '{count} uncommitted change', other: '{count} uncommitted changes' },
      untracked: '{count} untracked',
      noCommits: 'Compared with an empty tree: no commits yet',
      onBranch: 'Compared with HEAD {version} on {branch}',
      detached: 'Compared with HEAD {version}, detached',
    },
    change: { untrackedStatus: '{status}, untracked', untracked: 'untracked', repository: 'repository' },
    files: { compare: 'Compare with parent', parent: 'Parent {number} · {version}' },
    diff: {
      layout: 'Diff layout',
      loading: 'Loading diff…',
      show: 'Show diff',
      large: 'Large diff',
      repository: 'Repository inside the working tree',
    },
    notes: {
      commit: 'this commit',
      uncommitted: 'the uncommitted changes',
      range: 'this range',
      commitUnchanged: "which this commit doesn't change",
      uncommittedUnchanged: 'which has no uncommitted changes',
      rangeUnchanged: "which this range doesn't change",
      notInDiff: '{lines}, not in the diff',
    },
    review: {
      select: 'Select a file or lines in its diff to comment on them.',
      merge: 'Comments on a merge go on its diff with its first parent.',
    },
    offers: {
      notes: 'Notes from your agent',
      range: 'A range of commits',
      uncommitted: 'The uncommitted changes',
      replies: 'Replies from your agent',
      selection: '⌘↩ to send a selection',
      review: '⇧⌘↩ to send a review',
    },
    menus: {
      switchWorktree: 'Switch to Worktree',
      showUncommitted: 'Show Uncommitted Changes',
      copyBranch: 'Copy Branch Name',
      removeWorktree: 'Remove Worktree…',
      sendCommit: 'Send Commit to Agent',
      newBranch: 'New Branch from Here…',
      copyHash: 'Copy Hash',
      copySubject: 'Copy Subject',
      checkOut: 'Check Out {name}',
      switchAndPull: 'Switch to {name} and Pull{behind}',
      sendUncommitted: 'Send Uncommitted Changes to Agent',
    },
    notices: {
      notInHistory: "Commit {version} isn't in the loaded history: no branch or tag reaches it, or it's past the commit limit.",
      fileUnchanged: "{file} isn't changed in {version}.",
      noUncommitted: 'There are no uncommitted changes.',
      fileNoUncommitted: '{file} has no uncommitted changes.',
      noTextDiff: '{file} has no text diff to select {lines} in.',
      linesNotInDiff: {
        one: "{lines} isn't in the diff, which shows changed lines and the lines around them.",
        other: "{lines} aren't in the diff, which shows changed lines and the lines around them.",
      },
      someLinesInDiff: 'Only some of {lines} are in the diff, which shows changed lines and the lines around them.',
      selectedOnShow: { one: '{lines} is selected once you show the diff.', other: '{lines} are selected once you show the diff.' },
      noPatch: 'git diff returned no patch for {file}.',
      selectToSend: 'Select a commit or turn on {tool} to send it to your agent.',
      removedWorktree: 'Removed the worktree {folder}.',
      createdBranch: 'Created {name} at {version}.',
      unbornSwitch: 'HEAD is unborn: there are no branches to switch between until the first commit.',
      unbornNewBranch: "HEAD is unborn: there's no commit to start a branch at until the first commit.",
      showWorktree: "The worktree couldn't be shown: {error}",
      openWork: "The worktree's work couldn't be opened: {error}",
      openUncommitted: "The worktree's uncommitted changes couldn't be opened: {error}",
      reveal: "The worktree couldn't be shown in Finder: {error}",
      otherChanges: "Other worktrees' changes couldn't be read: {error}",
      fetchOnOpen: "Fetch on open couldn't start: {error}",
      layoutNotSaved: "The diff layout couldn't be saved: {error}",
      scopeNotSaved: "The branch choice couldn't be saved: {error}",
      followNotSaved: "The Follow HEAD choice couldn't be saved: {error}",
    },
  },
  plainWords: {
    panes: { log: 'Versions', details: 'Version details', diff: 'What changed' },
    uncommitted: {
      toggle: 'Unsaved changes',
      changes: 'Changes not saved as a version yet',
      none: 'No unsaved changes',
      count: { one: '{count} change not saved as a version yet', other: '{count} changes not saved as a version yet' },
      untracked: '{count} new',
      noCommits: 'Compared with nothing: there are no versions yet',
      onBranch: 'Compared with the latest version on {branch}',
      detached: 'Compared with the version the folder is on, not on a draft',
    },
    change: { untrackedStatus: '{status}, not in any version yet', untracked: 'new', repository: 'folder' },
    files: { compare: 'Compare with previous version', parent: 'Previous version {number} · {version}' },
    diff: {
      layout: 'Layout of what changed',
      loading: 'Loading what changed…',
      show: 'Show What Changed',
      large: 'Large change',
      repository: 'A folder with its own versions inside this one',
    },
    notes: {
      commit: 'this version',
      uncommitted: 'the changes not saved as a version yet',
      range: 'this range',
      commitUnchanged: "which this version doesn't change",
      uncommittedUnchanged: 'which has no unsaved changes',
      rangeUnchanged: "which this range doesn't change",
      notInDiff: '{lines}, not in what changed',
    },
    review: {
      select: 'Select a file, or lines in what changed, to comment on them.',
      merge: 'Comments on a version that combined a draft go on what changed since its first previous version.',
    },
    offers: {
      notes: 'Notes from your agent',
      range: 'Some versions to review',
      uncommitted: 'The changes not saved as a version yet',
      replies: 'Replies from your agent',
      selection: '⌘↩ to send a selection',
      review: '⇧⌘↩ to send a review',
    },
    menus: {
      switchWorktree: "Open This Draft's Folder",
      showUncommitted: 'Show Changes Not Saved as a Version Yet',
      copyBranch: 'Copy Draft Name',
      removeWorktree: "Remove This Draft's Folder…",
      sendCommit: 'Send Version to Agent',
      newBranch: 'New Draft from Here…',
      copyHash: 'Copy Version ID',
      copySubject: 'Copy Summary',
      checkOut: 'Switch to a Draft of {name}',
      switchAndPull: 'Switch to {name} and Get New Versions{behind}',
      sendUncommitted: 'Send Changes Not Saved as a Version Yet to Agent',
    },
    notices: {
      notInHistory: "This version isn't in the history Heres loaded: no draft or tag reaches it, or it's past the version limit.",
      fileUnchanged: "{file} isn't changed in this version.",
      noUncommitted: 'There are no unsaved changes.',
      fileNoUncommitted: '{file} has no unsaved changes.',
      noTextDiff: '{file} has no text changes to select {lines} in.',
      linesNotInDiff: {
        one: "{lines} isn't in what changed, which shows changed lines and the lines around them.",
        other: "{lines} aren't in what changed, which shows changed lines and the lines around them.",
      },
      someLinesInDiff: 'Only some of {lines} are in what changed, which shows changed lines and the lines around them.',
      selectedOnShow: { one: '{lines} is selected once you show what changed.', other: '{lines} are selected once you show what changed.' },
      noPatch: 'Heres got no changes for {file}.',
      selectToSend: 'Select a version or turn on {tool} to send it to your agent.',
      removedWorktree: "Removed the draft's folder {folder}.",
      createdBranch: 'Created the draft {name}.',
      unbornSwitch: 'There are no versions yet: there are no drafts to switch between until the first version.',
      unbornNewBranch: "There are no versions yet: there's no version to start a draft at until the first one.",
      showWorktree: "The folder couldn't be opened: {error}",
      openWork: "The folder's work couldn't be opened: {error}",
      openUncommitted: "The folder's unsaved changes couldn't be opened: {error}",
      reveal: "The folder couldn't be shown in Finder: {error}",
      otherChanges: "The other folders' changes couldn't be read: {error}",
      fetchOnOpen: "Checking for new versions on open couldn't start: {error}",
      layoutNotSaved: "The layout of what changed couldn't be saved: {error}",
      scopeNotSaved: "The draft choice couldn't be saved: {error}",
      followNotSaved: "The choice to follow the folder's version couldn't be saved: {error}",
    },
  },
};

/** The words no plain text contains, as regular expression alternatives matched whole and in any case. */
export const GIT_TERMS = [
  'commits?',
  'branch(es)?',
  'merged?',
  'diffs?',
  'repository',
  'repositories',
  'repo',
  'uncommitted',
  'worktrees?',
  'HEAD',
  'hash',
  'upstream',
  'remotes?',
  'fetch(ed)?',
  'pull(ed)?',
  'stash(ed)?',
  'checkout',
  'check out',
  'untracked',
  'staged',
  'detached',
  'rebase',
  'refs?',
];

/** The texts for a mode's tools: plain words while `plainWords` is chosen, else git terms. */
export function vocabulary(tools) {
  return tools.choices.words === 'plainWords' ? WORDS.plainWords : WORDS.gitTerms;
}

/** Fills a text's {placeholders} from `values`; a plural pair picks `one` or `other` by `values.count`; throws naming a placeholder without a value. */
export function fill(text, values = {}) {
  const form = typeof text === 'string' ? text : values.count === 1 ? text.one : text.other;
  return form.replace(/\{(\w+)\}/g, (_, name) => {
    if (!Object.hasOwn(values, name)) throw new Error(`fill: no value for {${name}} in ${JSON.stringify(form)}`);
    return String(values[name]);
  });
}
