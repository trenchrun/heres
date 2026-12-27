# Step 1: The command and its server

## Goal

GitCore reads the command that starts an entry of `launch.json`, and finds a server Heres started on whichever port it took. The bridge's two new requests decode. Nothing starts yet.

## Files affected

| File | Change |
|---|---|
| `Sources/GitCore/LaunchCommand.swift` | New: an entry's command, its text and its move to another port |
| `Sources/GitCore/SiteServers.swift` | `LaunchFile` reads commands; `resolve` takes started servers; `Listener.group` |
| `Sources/GitCore/BridgeRequest.swift` | `startServer`, `stopServer` |
| `Sources/GitCore/BridgeReply.swift` | `launch` and `run` in the `servers` reply |
| `Sources/ProcessLookup/Listeners.swift` | Each listener's process group |
| `Sources/ProcessLookup/Ports.swift` | New: whether a port is free, and a free port |
| `Sources/Heres/ServerFinder.swift` | Passes no started servers, and `launch` to the reply |
| `Sources/Heres/Bridge.swift` | Both requests fail with `startFailed`, saying that Heres can't start servers yet, until step 2 |
| `Tests/GitCoreTests/LaunchCommandTests.swift` | New |
| `Tests/GitCoreTests/SiteServersTests.swift` | Started servers |
| `Tests/GitCoreTests/BridgeRequestTests.swift`, `BridgeReplyTests.swift` | The requests and the reply's fields |
| `Tests/CLITests/ProcessLookupTests.swift` | Groups and ports |

## Change surface

### The command

```swift
/// What starts an entry's server: a program with its arguments, its folder in the worktree, its variables, and whether only its port will do.
public struct LaunchCommand: Sendable, Hashable {
    public let program: String, arguments: [String], folder: String, environment: [String: String], fixedPort: Bool
    public var text: String { get }
    public func moved(from old: Int, to new: Int) -> LaunchCommand
}

let command = entry.command?.moved(from: entry.origin.port, to: 49_812)
```

`LaunchServer` gains `entry: Int`, its place in `configurations` counted from 0 with the skipped entries included, and `command: LaunchCommand?`.

**Reading it,** a decision:

1. `runtimeExecutable` with `runtimeArgs` is the program and its arguments. `program` with `args` is `node` with the script and its arguments. Neither gives no command and no problem.
2. These give no command and a problem that names the entry:
   - both `runtimeExecutable` and `program`, which Claude's documentation doesn't describe;
   - an empty or non-text program, or arguments that aren't a list of texts;
   - a `cwd` that isn't text, or is outside the worktree;
   - an `env` that isn't an object of texts and numbers, or a name that is empty or contains `=`;
   - an `autoPort` that isn't true or false;
   - a control or format character in any part;
   - a `text` over 1,000 characters.
3. The entry stays a server to find, whatever its command's problem. The reply's `problem` is the file's first one, as today.
4. `cwd` resolves `.` and `..` by text alone. `${workspaceFolder}` at its start is the top level, and any other absolute path is refused. The result is relative, `""` for the top level. In other fields `${workspaceFolder}` stays as written.

**`text`** is one line, as a shell would take it: the variables as `NAME=value`, sorted by name, then the program and its arguments. A part with a character outside letters, digits and `_-./:=@%+,` is in single quotes.

**`moved`** replaces the old port in `--port <old>`, `--port=<old>` and `-p <old>`, and nothing else.

### Finding a started server

```swift
/// A server Heres started: the entry it came from, its process group, and the port Heres chose.
public struct StartedServer: Sendable, Equatable {
    public let id: UUID, server: LaunchServer, group: Int32, port: Int
}

public static func resolve(
    named: [LaunchServer], started: [StartedServer], listeners: [Listener], worktree: RepoKey, others: [RepoKey]
) -> [SiteServer]
```

`Listener` gains `group: Int32`. `SiteServer` gains `launch: LaunchServer?`, the entry when it has a command, and `run: UUID?`.

A decision, before today's rules:

1. A started server belongs to the entry with the same name and command. When no entry matches, it's listed after the named ones, under its own name and without `launch`.
2. When its group listens, the server is `running` with its `run`. Its port is the chosen one when the group listens there, else the group's lowest. Its origin is the entry's with that port.
3. When its group doesn't listen, an entry whose port another process of this worktree listens on is `running` without a `run`, as today. Any other is `notRunning` with its `run`, at the chosen port.
4. The port a started server took isn't listed again as a found server.

Without started servers, results are as today.

### Ports

```swift
extension ProcessLookup {
    /// Whether nothing listens on a port, on any address of either IP version.
    public static func isFree(port: Int) -> Bool
    /// A port the system picks that is free on both; nil when it finds none.
    public static func freePort() -> Int?
}
```

A port is free when a socket binds it on the IPv4 wildcard and another on the IPv6 one, without `SO_REUSEADDR`. The two are tried one after the other, since the IPv6 socket may take both.

### Bridge

| Request | Params |
|---|---|
| `startServer` | `entry`, a whole number from 0; `command`, 1 to 1,000 characters; `folder`, `""` or a relative folder |
| `stopServer` | `id`, a UUID |

The `servers` reply's `launch` and `run` are as in the [summary](summary.md#bridge-contract). `run` is null until step 2.

## Verification

- `swift test --filter LaunchCommandTests`:
  - each documented example, `program`, and an entry without a command;
  - each problem above, with the entry still listed;
  - `cwd`: relative, `${workspaceFolder}`, `${workspaceFolder}/apps/web`, `..` that stays inside and one that leaves;
  - `text` with quotes, spaces, variables, and a single quote in an argument;
  - `moved` for the three forms, and for an equal number that isn't a port argument.
- `SiteServersTests`: a started server on its chosen port, on another port, on two ports, not listening, with its entry edited, and beside one another worktree runs. Existing cases keep their expectations.
- `BridgeRequestTests`, `BridgeReplyTests`: valid and refused params, null and present fields.
- `ProcessLookupTests`: a listener's group; a port taken on `0.0.0.0`, on `127.0.0.1` and on `::1` isn't free; `freePort()` is free.
- `swift test`, `scripts/build.sh debug`.
