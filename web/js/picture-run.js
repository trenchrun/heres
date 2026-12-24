/** Takes pictures of a version's pages one by one, from the page's plan, with the bridge's request passed in. */

/** @typedef {{ hash: string, origin: string, pages: string[] }} Plan   hash: the version's; pages: the addresses to take, in order */

// the app's refusal of a page its window no longer shows
const HIDDEN = 'worktreeHidden';

/** Takes a version's wanted pages one by one; `plan` and `isCurrent` tell what the page knows, and `onKept` and `onFailed` get each address. */
export function pictureRunner({ request, plan, isCurrent, onKept, onFailed }) {
  // the addresses whose take was answered, by version
  const tried = new Map();
  let running = null;
  let again = false;

  // false when the run ends on the page
  async function take({ hash, origin }, address, done) {
    let taken = null;
    let failure = null;
    try {
      taken = await request('takeSitePicture', { hash, origin, address });
    } catch (error) {
      if (error.code === HIDDEN) return false;
      failure = error;
    }
    // files that changed meanwhile may be why the page failed or is missing too
    if (!(await isCurrent(hash))) return false;
    done.add(address);
    if (taken !== null) done.add(taken.address);
    if (taken !== null && taken.id !== null) {
      try {
        await request('keepSitePicture', { id: taken.id });
        onKept(hash, taken.address);
      } catch (error) {
        failure = error;
      }
    }
    if (failure !== null) onFailed(hash, address, failure.message);
    return true;
  }

  async function run() {
    const planned = await plan();
    if (planned === null) return;
    if (!tried.has(planned.hash)) tried.set(planned.hash, new Set());
    const done = tried.get(planned.hash);
    for (const address of planned.pages) {
      // an earlier page may have led to this one
      if (!done.has(address) && !(await take(planned, address, done))) return;
    }
  }

  async function runAll() {
    do {
      again = false;
      try {
        await run();
      } catch (error) {
        if (!again) throw error;
      }
    } while (again);
  }

  return {
    /** Starts a run, or has the running one check again at its end; settles once no run is left, rejecting with a failed plan's or check's error. */
    check() {
      if (running !== null) {
        again = true;
        return running;
      }
      running = runAll().finally(() => {
        running = null;
      });
      return running;
    },

    /** The addresses of a version already tried. */
    tried(hash) {
      return [...(tried.get(hash) ?? [])];
    },
  };
}
