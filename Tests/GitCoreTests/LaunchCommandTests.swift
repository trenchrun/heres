import Foundation
import GitCore
import Testing

private func parse(_ entries: String) -> (servers: [LaunchServer], problem: String?) {
    LaunchFile.parse(Data("{\"configurations\": [\(entries)]}".utf8))
}

private func command(
    _ program: String, _ arguments: [String] = [], folder: String = "", environment: [String: String] = [:], fixedPort: Bool = false
) -> LaunchCommand {
    LaunchCommand(program: program, arguments: arguments, folder: folder, environment: environment, fixedPort: fixedPort)
}

@Suite struct LaunchCommandReadingTests {
    @Test(arguments: [
        (#"{"name": "web", "runtimeExecutable": "yarn", "runtimeArgs": ["dev"], "port": 3000}"#, command("yarn", ["dev"])),
        (#"{"name": "frontend", "runtimeExecutable": "npm", "runtimeArgs": ["run", "dev"], "cwd": "apps/web", "port": 3000, "autoPort": true}"#,
         command("npm", ["run", "dev"], folder: "apps/web")),
        (#"""
         {"name": "api", "runtimeExecutable": "npm", "runtimeArgs": ["run", "start"], "cwd": "server", "port": 8080,
          "env": {"NODE_ENV": "development"}, "autoPort": false}
         """#, command("npm", ["run", "start"], folder: "server", environment: ["NODE_ENV": "development"], fixedPort: true)),
        (#"{"name": "my-app", "runtimeExecutable": "npm", "runtimeArgs": ["run", "dev"], "port": 8443, "url": "https://localhost:8443"}"#,
         command("npm", ["run", "dev"])),
        (#"{"name": "server", "program": "server.js", "args": ["--verbose"], "port": 4000}"#, command("node", ["server.js", "--verbose"])),
    ])
    func aDocumentedExampleGivesItsCommand(entry: String, expected: LaunchCommand) {
        let (servers, problem) = parse(entry)

        #expect(servers.map(\.command) == [expected])
        #expect(problem == nil)
    }

    @Test(arguments: [
        #"{"name": "web", "port": 3000}"#, #"{"name": "web", "url": "https://app.localhost:3000"}"#,
        #"{"name": "web", "runtimeExecutable": null, "runtimeArgs": ["dev"], "args": 7, "cwd": "../elsewhere"}"#,
    ])
    func anEntryWithoutAProgramHasNoCommandAndNoProblem(entry: String) {
        let (servers, problem) = parse(entry)

        #expect(servers.map(\.command) == [nil])
        #expect(problem == nil)
    }

    @Test func nullFieldsCountAsAbsentAndNumbersInEnvBecomeText() {
        let (servers, problem) = parse(#"""
        {"runtimeExecutable": "npm", "program": null, "runtimeArgs": null, "cwd": null, "autoPort": null, "env": {"PORT": 4000, "RATIO": 1.5, "EMPTY": ""}}
        """#)

        #expect(servers.map(\.command) == [command("npm", environment: ["PORT": "4000", "RATIO": "1.5", "EMPTY": ""])])
        #expect(problem == nil)
    }

    @Test func anEntrysPlaceCountsTheSkippedOnes() {
        let servers = parse(#""text", {"name": "web", "program": "a.js"}, {"name": "api", "port": 0}, {"name": "docs"}"#).servers

        #expect(servers.map(\.name) == ["web", "docs"])
        #expect(servers.map(\.entry) == [1, 3])
    }

    @Test(arguments: [
        (#""runtimeExecutable": "npm", "program": "a.js""#, "has both a runtimeExecutable and a program"),
        (#""runtimeExecutable": "", "runtimeArgs": ["dev"]"#, "has an empty runtimeExecutable"),
        (#""runtimeExecutable": ["npm"]"#, "has a runtimeExecutable that isn't text"),
        (#""program": """#, "has an empty program"), (#""program": 7"#, "has a program that isn't text"),
        (#""runtimeExecutable": "npm", "runtimeArgs": "run dev""#, "has runtimeArgs that aren't a list of texts"),
        (#""program": "a.js", "args": ["--port", 3000]"#, "has args that aren't a list of texts"),
        (#""program": "a.js", "cwd": 7"#, "has a cwd that isn't text"),
        (#""program": "a.js", "env": ["A=1"]"#, "has an env that isn't an object of texts and numbers"),
        (#""program": "a.js", "env": {"A": true}"#, "has an env that isn't an object of texts and numbers"),
        (#""program": "a.js", "env": {"A": null}"#, "has an env that isn't an object of texts and numbers"),
        (#""program": "a.js", "env": {"A": Infinity}"#, "has an env that isn't an object of texts and numbers"),
        (#""program": "a.js", "env": {"": "1"}"#, "has an env with a name that is empty or contains ="),
        (#""program": "a.js", "env": {"A=B": "1"}"#, "has an env with a name that is empty or contains ="),
        (#""program": "a.js", "env": {"A=\u0301": "1"}"#, "has an env with a name that is empty or contains ="),
        (#""program": "a.js", "autoPort": "false""#, "has an autoPort that isn't true or false"),
    ])
    func aCommandHeresCantUseIsNamedAndItsServerStaysListed(fields: String, reason: String) {
        let (servers, problem) = parse("{\"name\": \"web\", \"port\": 5173, \(fields)}")

        #expect(servers == [LaunchServer(name: "web", origin: ServerOrigin(localPort: 5173), attaches: false)])
        #expect(problem == "“web” in .claude/launch.json \(reason).")
    }

    @Test(arguments: [
        (#""runtimeExecutable": "npm\n""#, "runtimeExecutable"), (#""program": "a\u202e.js""#, "program"),
        (#""runtimeExecutable": "npm", "runtimeArgs": ["run", "dev\u0007"]"#, "runtimeArgs"), (#""program": "a.js", "args": ["\u001b[2J"]"#, "args"),
        (#""program": "a.js", "args": ["a\u2028b"]"#, "args"), (#""program": "a.js", "cwd": "web\r\n""#, "cwd"),
        (#""program": "a.js", "env": {"A\t": "1"}"#, "env"), (#""program": "a.js", "env": {"A": "\u200b"}"#, "env"),
    ])
    func aCharacterThatWouldHidePartOfTheCommandIsRefused(fields: String, field: String) {
        let (servers, problem) = parse("{\"name\": \"web\", \(fields)}")

        #expect(servers.map(\.command) == [nil])
        #expect(problem == "“web” in .claude/launch.json has a control or format character in its \(field).")
    }

    @Test func aCommandHasAtMost1000Characters() {
        // `node a.js ` has 10
        func entry(_ count: Int) -> String { "{\"program\": \"a.js\", \"args\": [\"\(String(repeating: "x", count: count))\"]}" }

        let longest = parse(entry(990)), over = parse(entry(991))

        #expect(longest.servers.first?.command?.text.count == 1_000)
        #expect(longest.problem == nil)
        #expect(over.servers.map(\.command) == [nil])
        #expect(over.problem == "Entry 1 in .claude/launch.json has a command over 1,000 characters.")
    }

    @Test func theProblemIsTheFilesFirstOne() {
        let problem = parse(#"{"name": "a", "program": ""}, {"name": "b", "port": 0}"#).problem

        #expect(problem == "“a” in .claude/launch.json has an empty program.")
    }
}

@Suite struct LaunchCommandFolderTests {
    @Test(arguments: [
        ("", ""), (".", ""), ("apps/web", "apps/web"), ("./apps//web/", "apps/web"), ("apps/../site", "site"), ("apps/web/../..", ""),
        ("${workspaceFolder}", ""), ("${workspaceFolder}/", ""), ("${workspaceFolder}/apps/web", "apps/web"), ("..apps", "..apps"),
    ])
    func aCwdInTheWorktreeIsRelativeToItsTopLevel(cwd: String, folder: String) {
        let (servers, problem) = parse("{\"program\": \"a.js\", \"cwd\": \"\(cwd)\"}")

        #expect(servers.first?.command?.folder == folder)
        #expect(problem == nil)
    }

    @Test(arguments: [
        "..", "../shop", "apps/../../shop", "/", "/tmp/shop", "${workspaceFolder}-old", "${workspaceFolder}/..", "${workspaceFolder}/../shop",
        "../\u{301}shop", "/\u{301}tmp",
    ])
    func aCwdOutsideTheWorktreeIsRefused(cwd: String) {
        let (servers, problem) = parse("{\"name\": \"web\", \"program\": \"a.js\", \"cwd\": \"\(cwd)\"}")

        #expect(servers.map(\.command) == [nil])
        #expect(problem == "“web” in .claude/launch.json has a cwd outside the project's folder: \(cwd)")
    }

    @Test func workspaceFolderStaysAsWrittenInOtherFields() {
        let servers = parse(#"{"program": "${workspaceFolder}/a.js", "env": {"ROOT": "${workspaceFolder}"}}"#).servers

        #expect(servers.map(\.command) == [command("node", ["${workspaceFolder}/a.js"], environment: ["ROOT": "${workspaceFolder}"])])
    }
}

@Suite struct LaunchCommandTextTests {
    @Test(arguments: [
        (command("npm", ["run", "dev"], folder: "apps/web"), "npm run dev"),
        (command("/opt/bin/x_1", ["--port=3000", "a@b:c,d%e+f"]), "/opt/bin/x_1 --port=3000 a@b:c,d%e+f"),
        (command("node", ["my server.js", "", "$HOME", "a;b", "~/x", "café"]), "node 'my server.js' '' '$HOME' 'a;b' '~/x' 'café'"),
        (command("node", ["it's", "'\u{301}"]), #"node 'it'\''s' ''\''"# + "\u{301}'"),
        (command("npm", environment: ["PORT": "4000", "NODE_ENV": "a b", "EMPTY": ""]), "EMPTY='' NODE_ENV='a b' PORT=4000 npm"),
        (command("A=1", ["npm"]), "'A=1' npm"),
    ])
    func theTextIsOneLineAsAShellWouldTakeIt(command: LaunchCommand, text: String) {
        #expect(command.text == text)
    }
}

@Suite struct LaunchCommandPortTests {
    @Test(arguments: [
        (["dev", "--port", "3000"], ["dev", "--port", "4000"]), (["dev", "--port=3000"], ["dev", "--port=4000"]),
        (["dev", "-p", "3000"], ["dev", "-p", "4000"]),
        (["-p", "3000", "--port", "3000"], ["-p", "4000", "--port", "4000"]),
    ])
    func anArgumentNamingTheOldPortNamesTheNewOne(arguments: [String], moved: [String]) {
        #expect(command("next", arguments, folder: "web").moved(from: 3000, to: 4000) == command("next", moved, folder: "web"))
    }

    @Test(arguments: [
        ["3000"], ["--limit", "3000"], ["--port", "5000"], ["--port=30000"], ["--port", "dev", "3000"], ["-p3000"], ["--report=3000"], ["--port"],
    ])
    func anythingElseStaysAsWritten(arguments: [String]) {
        let original = command("next", arguments, environment: ["PORT": "3000"])

        #expect(original.moved(from: 3000, to: 4000) == original)
    }
}
