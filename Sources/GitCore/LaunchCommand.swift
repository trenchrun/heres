import Foundation

/// What starts an entry's server: a program with its arguments, its folder in the worktree, its variables, and whether only its port will do.
public struct LaunchCommand: Sendable, Hashable {
    /// The most characters its text has.
    public static let textLimit = 1_000
    private static let plainCharacters = Set("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-./:=@%+,".utf8)

    public let program: String, arguments: [String], folder: String, environment: [String: String], fixedPort: Bool

    public init(program: String, arguments: [String], folder: String, environment: [String: String], fixedPort: Bool) {
        self.program = program
        self.arguments = arguments
        self.folder = folder
        self.environment = environment
        self.fixedPort = fixedPort
    }

    /// The command on one line, as a shell would take it: its variables by name, then the program and its arguments.
    public var text: String {
        let variables = environment.sorted { $0.key < $1.key }.map { "\(Self.quoted($0.key))=\(Self.quoted($0.value))" }
        // a shell reads an unquoted first word with = as a variable
        let program = Self.quoted(program, always: program.utf8.contains(UInt8(ascii: "=")))
        return (variables + [program] + arguments.map { Self.quoted($0) }).joined(separator: " ")
    }

    /// The command with the old port replaced in its `--port <old>`, `--port=<old>` and `-p <old>` arguments.
    public func moved(from old: Int, to new: Int) -> LaunchCommand {
        let moved = arguments.enumerated().map { index, argument in
            if argument == "--port=\(old)" { return "--port=\(new)" }
            return argument == "\(old)" && index > 0 && ["--port", "-p"].contains(arguments[index - 1]) ? "\(new)" : argument
        }
        return LaunchCommand(program: program, arguments: moved, folder: folder, environment: environment, fixedPort: fixedPort)
    }

    private static func quoted(_ part: String, always: Bool = false) -> String {
        if !always, !part.isEmpty, part.utf8.allSatisfy(plainCharacters.contains) { return part }
        // by scalar, since a quote and a combining mark after it are one character
        return part.unicodeScalars.reduce(into: "'") { $0 += $1 == "'" ? #"'\''"# : String($1) } + "'"
    }
}

extension LaunchCommand {
    /// Why an entry's command can't be used, as the end of a sentence on the entry.
    struct Problem: Error {
        let reason: String
    }

    private static let workspaceFolder = "${workspaceFolder}"

    /// Reads the command from an entry's fields that aren't null; nil when they name no program.
    init?(fields: [String: JSONValue]) throws(Problem) {
        let programs = ["runtimeExecutable", "program"].filter { fields[$0] != nil }
        guard let programField = programs.first else { return nil }
        if programs.count > 1 { throw Problem(reason: "has both a runtimeExecutable and a program.") }
        guard case .string(let program) = fields[programField] else { throw Problem(reason: "has a \(programField) that isn't text.") }
        if program.isEmpty { throw Problem(reason: "has an empty \(programField).") }
        try Self.check(program, programField)

        let isScript = programField == "program", listed = try Self.arguments(fields, isScript ? "args" : "runtimeArgs")
        let folder = try Self.folder(fields["cwd"]), environment = try Self.environment(fields["env"]), fixedPort: Bool
        switch fields["autoPort"] {
        case nil: fixedPort = false
        case .bool(let auto): fixedPort = !auto
        default: throw Problem(reason: "has an autoPort that isn't true or false.")
        }
        self.init(
            program: isScript ? "node" : program, arguments: isScript ? [program] + listed : listed, folder: folder, environment: environment,
            fixedPort: fixedPort
        )
        if text.count > Self.textLimit { throw Problem(reason: "has a command over 1,000 characters.") }
    }

    private static func arguments(_ fields: [String: JSONValue], _ field: String) throws(Problem) -> [String] {
        guard let value = fields[field] else { return [] }
        let problem = Problem(reason: "has \(field) that aren't a list of texts.")
        guard case .array(let items) = value else { throw problem }
        return try items.map { (item) throws(Problem) in
            guard case .string(let text) = item else { throw problem }
            try check(text, field)
            return text
        }
    }

    private static func environment(_ value: JSONValue?) throws(Problem) -> [String: String] {
        guard let value else { return [:] }
        let problem = Problem(reason: "has an env that isn't an object of texts and numbers.")
        guard case .object(let object) = value else { throw problem }
        var environment: [String: String] = [:]
        for (name, value) in object.sorted(by: { $0.key < $1.key }) {
            if name.isEmpty || name.utf8.contains(UInt8(ascii: "=")) { throw Problem(reason: "has an env with a name that is empty or contains =.") }
            let text: String
            switch value {
            case .string(let string): text = string
            case .number(let number) where number.isFinite: text = Int(exactly: number).map(String.init) ?? "\(number)"
            default: throw problem
            }
            try check(name, "env")
            try check(text, "env")
            environment[name] = text
        }
        return environment
    }

    // the folder relative to the worktree's top level, read as text alone and by scalar, since a slash and a combining mark are one character
    private static func folder(_ value: JSONValue?) throws(Problem) -> String {
        guard let value else { return "" }
        guard case .string(let cwd) = value else { throw Problem(reason: "has a cwd that isn't text.") }
        try check(cwd, "cwd")
        let outside = Problem(reason: "has a cwd outside the project's folder: \(cwd)")
        var path = cwd.unicodeScalars[...]
        if cwd.hasPrefix(workspaceFolder) {
            path = path.dropFirst(workspaceFolder.unicodeScalars.count)
            guard path.isEmpty || path.first == "/" else { throw outside }
        } else if path.first == "/" {
            throw outside
        }
        var folders: [String] = []
        for part in path.split(separator: "/").map({ String($0) }) where part != "." {
            if part != ".." {
                folders.append(part)
            } else if folders.popLast() == nil {
                throw outside
            }
        }
        return folders.joined(separator: "/")
    }

    // refuses what would hide or reorder a part of the command where it's shown
    private static func check(_ text: String, _ field: String) throws(Problem) {
        let hidden: Set<Unicode.GeneralCategory> = [.control, .format, .lineSeparator, .paragraphSeparator]
        if text.unicodeScalars.contains(where: { hidden.contains($0.properties.generalCategory) }) {
            throw Problem(reason: "has a control or format character in its \(field).")
        }
    }
}
