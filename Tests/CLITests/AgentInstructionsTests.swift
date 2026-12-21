import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct AgentInstructionsTests {
    @Test(arguments: [("product", bothSentences), ("engineering", nil)] as [(String, String?)])
    func aRepositoryGetsTheInstructionsOfItsModesDefaults(mode: String, expected: String?) async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"\#(mode)"}"#)

            #expect(instructions(state, commonDir: "/tmp/one/.git") == Reported(instructions: expected, failures: []))
        }
    }

    @Test func noCommonDirGivesNoInstructionsWithoutReadingTheModesFile() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2}"#)

            #expect(instructions(state, commonDir: nil) == Reported(instructions: nil, failures: []))
        }
    }

    @Test func aMissingModesFileGivesNoInstructionsAndReportsNothing() async throws {
        try await withStateFolder { state in
            #expect(instructions(state, commonDir: "/tmp/one/.git") == Reported(instructions: nil, failures: []))
        }
    }

    @Test func anUnreadableModesFileGivesNoInstructionsAndIsReportedOnce() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            let path = ModeSettings.fileURL(besides: state.file).path
            #expect(instructions(state, commonDir: "/tmp/one/.git") == Reported(instructions: nil, failures: [
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits, Plain replies and Version notes are off until it's fixed.",
            ]))
        }
    }

    @Test func theSessionInstructionStaysWithinItsCap() {
        #expect(CLI.taskCommitsSessionInstruction.count <= AgentCosts.sessionInstruction)
    }

    @Test func versionNotesInstructionStaysWithinItsCap() {
        #expect(CLI.versionNotesSessionInstruction.count <= AgentCosts.versionNotesInstruction)
    }

    @Test(arguments: [
        (["taskCommits", "versionNotes"], [sessionText, versionNotesText]),
        (["versionNotes", "taskCommits"], [sessionText, versionNotesText]),
        (["taskCommits"], [sessionText]),
        (["versionNotes"], [versionNotesText]),
        ([], []),
    ] as [([String], [String])])
    func theSessionInstructionsAreThoseOfTheToolsOnTaskCommitsFirst(on: [String], expected: [String]) {
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.subtract(["taskCommits", "versionNotes"])
        tools.on.formUnion(on)

        #expect(CLI.sessionInstructions(tools) == expected)
    }

    @Test func withBothOnTheSessionInstructionJoinsThemWithABlankLine() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product"}"#)

            #expect(session(state, commonDir: "/tmp/one/.git").instructions == sessionText + "\n\n" + versionNotesText)
        }
    }

    @Test func withOnlyVersionNotesOnTheSessionInstructionIsItsAlone() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"product","tools":{"product":{"taskCommits":false}}}"#)

            #expect(session(state, commonDir: "/tmp/one/.git") == Reported(instructions: versionNotesText, failures: []))
        }
    }

    @Test(arguments: [("product", sessionText + "\n\n" + versionNotesText), ("engineering", nil)] as [(String, String?)])
    func aRepositoryGetsTheSessionInstructionsOfItsModesDefaults(mode: String, expected: String?) async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"\#(mode)"}"#)

            #expect(session(state, commonDir: "/tmp/one/.git") == Reported(instructions: expected, failures: []))
        }
    }

    @Test func noCommonDirGivesNoSessionInstructionWithoutReadingTheModesFile() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2}"#)

            #expect(session(state, commonDir: nil) == Reported(instructions: nil, failures: []))
        }
    }

    @Test func anUnreadableModesFileGivesNoSessionInstructionAndIsReportedOnce() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":2,"defaultMode":"product"}"#)

            let path = ModeSettings.fileURL(besides: state.file).path
            #expect(session(state, commonDir: "/tmp/one/.git") == Reported(instructions: nil, failures: [
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits, Plain replies and Version notes are off until it's fixed.",
            ]))
        }
    }

    @Test func anInvalidModesFileIsAnErrorNamingTheKeyAndTheFile() async throws {
        try await withStateFolder { state in
            try state.writeModes(#"{"version":1,"defaultMode":"design"}"#)

            let path = ModeSettings.fileURL(besides: state.file).path
            #expect(throws: CLIError("Invalid defaultMode in \(path): expected engineering or product.")) {
                try CLI.readModes(besides: state.file)
            }
        }
    }
}

private let bothSentences = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit once every comment has its reply."

private let sessionText = "The user reviews this repository in Heres, their Git client, one version per task, so they want a commit after each "
    + "task without being asked. Its subject, under 60 characters, says in plain words what changed, as the project's users would see it; its body "
    + "says in one to three sentences what changed for those users, without code terms, then your usual trailers follow. They want nothing pushed "
    + "unless they ask. New branches and worktrees get names of a few plain words, such as new-pricing-page."

private let versionNotesText = "The user reviews each version in Heres, which shows changed files, documents, images and static web pages but "
    + "can't run the software. When a task changes what an app's screens, an email, a bot's messages or a server's responses show or do, keep "
    + "notes with the task's commit once it's made, with Heres' keep_notes tool or `heres notes --keep` as the heres skill's version-notes.md "
    + "says: a screenshot of each changed screen or email, an example such as a request and its response or a short conversation, and the "
    + "results of checks you ran, each with a sentence or two in plain words."

private struct Reported: Equatable {
    let instructions: String?
    let failures: [String]
}

private func instructions(_ state: StateFolder, commonDir: String?) -> Reported {
    var failures: [String] = []
    let instructions = CLI.reviewInstructions(commonDir: commonDir, besides: state.file) { failures.append($0.message) }
    return Reported(instructions: instructions, failures: failures)
}

private func session(_ state: StateFolder, commonDir: String?) -> Reported {
    var failures: [String] = []
    let instruction = CLI.sessionInstruction(commonDir: commonDir, besides: state.file) { failures.append($0.message) }
    return Reported(instructions: instruction, failures: failures)
}
