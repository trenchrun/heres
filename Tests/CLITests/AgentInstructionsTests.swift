import Foundation
import GitCore
import Testing
@testable import heres_cli

@Suite struct AgentInstructionsTests {
    @Test(arguments: [CLI.plainRepliesSentence, CLI.taskCommitsReviewSentence])
    func eachReviewSentenceStaysWithinItsCap(sentence: String) {
        #expect(sentence.count <= AgentCosts.reviewSentence)
    }

    @Test(arguments: [
        (["plainReplies", "taskCommits"], bothSentences),
        (["plainReplies"], "The user asks for replies in plain words, without code, file names or git terms."),
        (["taskCommits"], "The user asks you to commit once every comment has its reply."),
        ([], nil),
    ] as [([String], String?)])
    func theInstructionsHoldTheSentencesOfTheToolsOnPlainRepliesFirst(on: [String], expected: String?) {
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.subtract(["plainReplies", "taskCommits"])
        tools.on.formUnion(on)

        #expect(CLI.reviewInstructions(tools) == expected)
    }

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
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits and Plain replies are off until it's fixed.",
            ]))
        }
    }

    @Test func theSessionInstructionStaysWithinItsCap() {
        #expect(CLI.taskCommitsSessionInstruction.count <= AgentCosts.sessionInstruction)
    }

    @Test(arguments: [("product", sessionText), ("engineering", nil)] as [(String, String?)])
    func aRepositoryGetsTheSessionInstructionOnlyWhenItsModeHasTaskCommitsOn(mode: String, expected: String?) async throws {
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
                "Invalid version in \(path): 2 isn't one this version of Heres reads; Task commits and Plain replies are off until it's fixed.",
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
