# Step 1: Finding servers

## Goal

The app answers a new `servers` request with the shown worktree's site servers: those `.claude/launch.json` names and those found by the folder their process works in, each with its state. Nothing in the window uses it yet.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/SiteServers.swift` | New: a local server's address, `launch.json`'s parser, a listening process, and the rule that gives servers their states |
| `Sources/GitCore/BridgeRequest.swift` | The `servers` request |
| `Sources/ProcessLookup/Listeners.swift` | New: the user's listening processes, from `libproc` |
| `Sources/Heres/ServerFinder.swift` | New: joins the file, the processes and the answers to `/` |
| `Sources/Heres/Bridge.swift` | Answers `servers` |
| `Sources/Heres/WorktreePage.swift` | Gives the finder the worktree and the other worktrees' top levels |
| `resources/Info.plist` | The App Transport Security keys |
| `Tests/GitCoreTests/SiteServersTests.swift` | New |
| `Tests/GitCoreTests/BridgeRequestTests.swift` | `servers` decodes, and refuses params |
| `Tests/CLITests/ProcessLookupTests.swift` | A listener the test opens is found |
| `Tests/AppTests/ServerFinderTests.swift` | New: what counts as HTML, and when an answer is kept |
| `CLAUDE.md` | Architecture's GitCore and ProcessLookup lines, and the rule on what Heres contacts |

## Change surface

### `SiteServers.swift`

```swift
/// A site server's address on this Mac: http or https, a loopback host in lowercase, and a port.
public struct ServerOrigin: Sendable, Hashable, CustomStringConvertible {
    public let scheme: String, host: String, port: Int
    public init(_ text: String) throws(GitError)
    public init(localPort: Int)
}
```

- Accepted hosts: `localhost`, names ending in `.localhost`, `127.0.0.1`, `[::1]`. A missing port is 80 or 443 by scheme. Ports are 1 to 65535.
- Refused, as `invalidRequest` naming `url`: another scheme or host (`localhost.evil.com` included), a user or password, and a path other than `/`, a query or a fragment.
- `description` is the origin without a trailing slash, keeping `::1` in brackets and leaving out a scheme's default port, as `location.origin` does.

```swift
/// An entry of launch.json: its name, its address, and whether it attaches to a server the user runs.
public struct LaunchServer: Sendable, Equatable { public let name: String?, origin: ServerOrigin, attaches: Bool }

/// A process listening on a TCP port: its folder, nil when unreadable.
public struct Listener: Sendable, Hashable { public let pid: Int32, started: Int64, folder: String?, port: Int }

/// A worktree's site server, as the `servers` reply carries it without `html`.
public struct SiteServer: Sendable, Equatable {
    public enum State: String, Sendable { case running, notRunning, otherWorktree, elsewhere }
    public let name: String?, origin: ServerOrigin, state: State, place: String?, instance: String?, attaches: Bool
}

public enum LaunchFile {
    public static func parse(_ data: Data) -> (servers: [LaunchServer], problem: String?)
}

public enum SiteServers {
    public static func resolve(named: [LaunchServer], listeners: [Listener], worktree: RepoKey, others: [RepoKey]) -> [SiteServer]
}

let servers = SiteServers.resolve(named: launch.servers, listeners: ProcessLookup.listeners(), worktree: key, others: others)
```

**`launch.json`**

- Read from the shown worktree's top level through GitCore's working-file read, which follows no symlink, up to 256 KB. A missing file gives no servers and no problem.
- Parsed with `allowsJSON5`. Only `configurations`, and `name`, `port`, `url`, `runtimeExecutable` and `program` in its entries, are read. Other keys are ignored.
- An entry's address is its `url`, else `http://localhost:<port>`, with 3000 for a missing port. It attaches when it has a `url` and neither `runtimeExecutable` nor `program`.
- A malformed file gives no servers and a problem. A bad entry is skipped, and the first bad entry's problem is reported, naming it: "“staging” in .claude/launch.json isn't on this Mac: https://staging.example.com".

**The states**, a decision:

1. A listener belongs to the deepest worktree, among the shown one and `others`, that is its folder or contains it. Folders are compared as `RepoKey` paths.
2. A named entry takes the listeners on its port:
   - one in the shown worktree: `running`;
   - else one in another worktree: `otherWorktree`;
   - else one anywhere: `elsewhere`, or `running` when the entry attaches;
   - none: `notRunning`.
3. The shown worktree's other listeners each give an unnamed `running` server per port, at `http://localhost:<port>`, by port ascending, after the named ones in file order.
4. Several listeners on one port are one server. `instance` is their `<pid>:<started>` values, sorted and joined.
5. `place` is relative to the worktree for a listener in it, else the last component of the listener's folder.

### `Listeners.swift`

```swift
extension ProcessLookup {
    /// The user's processes listening on TCP ports, with their folders; a process that ends meanwhile is left out.
    public static func listeners() -> [Listener]
}
```

It uses `proc_listpids` for the user's processes, `PROC_PIDVNODEPATHINFO` for the folder, `PROC_PIDFDSOCKETINFO` for sockets in the listen state, and `entry(_:)` for the start time. Buffers grow when the kernel reports more than they hold.

### `ServerFinder`

```swift
/// Finds a worktree's site servers and asks each running one whether it serves HTML at `/`.
@MainActor
final class ServerFinder {
    init(client: GitClient, others: @escaping @MainActor () -> [String])
    func reply() async -> BridgeReply
}
```

- **What it asks.** A GET of `/` with `Accept: text/html`, 3 seconds at most, in an ephemeral session, stopped once the headers arrive. `running` servers are asked at the same time.
- **`html`:** true for a redirect, which isn't followed, or for a `text/html` or `application/xhtml+xml` type at any status. False for any other answer. Null for none, and for servers not asked.
- **Kept answers.** True and false are kept per origin and `instance`. Null is asked again at the next lookup.
- **Nobody seen listening.** A named entry in `notRunning` is asked too, since another user's process isn't visible. If it answers, an attaching entry becomes `running`, and another becomes `elsewhere`.
- **Left out:** unnamed servers whose `html` is false.
- **Certificates:** a self-signed one is accepted, as every address asked is local.
- The scan and file read run off the main actor.

### The request

`servers` takes no params. The reply is the summary's [bridge contract](summary.md#bridge-contract); `attaches` isn't in it.

### `Info.plist`

`NSAppTransportSecurity` holds:

- `NSAllowsLocalNetworking`: true;
- `NSExceptionDomains` › `localhost`: `NSIncludesSubdomains` and `NSExceptionAllowsInsecureHTTPLoads`, both true.

Other `http` addresses stay refused.

### `CLAUDE.md`

- The GitCore line gains reading `launch.json` and resolving a worktree's site servers. The ProcessLookup line gains the listening processes.
- The rule beginning "Besides git, Heres contacts only GitHub" gains: and the site servers running on this Mac, only while the Website view is open: `/`, to learn which serve pages, and the preview's pages.

## Verification

- `swift test`:
  - addresses: each accepted form with its description, and each refused form;
  - `launch.json`: comments and trailing commas, a missing port, a `url` with and without a command, a non-local address beside a good entry, a file that isn't JSON, unknown keys;
  - states: each of the four; a worktree nested in the shown one; a sibling folder sharing a name prefix; two listeners on one port; the order;
  - `ProcessLookup.listeners()` finds a socket the test opens on port 0, with the test's PID and folder, and no longer finds it once closed;
  - HTML answers by type, status and redirect, and which answers are kept, as pure rules without a network.
- `scripts/build.sh debug`, then `plutil -p` on the built app's `Info.plist` shows the keys.
