import Testing
import GitCore

@Suite struct ReviewInstructionsTests {
    @Test(arguments: [ReviewInstructions.plainReplies, ReviewInstructions.taskCommits, ReviewInstructions.messageCommits])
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

        #expect(tools.reviewInstructions == expected)
    }

    @Test(arguments: [
        (["plainReplies", "taskCommits"], bothMessageSentences),
        (["plainReplies"], "The user asks for replies in plain words, without code, file names or git terms."),
        (["taskCommits"], "The user asks you to commit the changes."),
        ([], nil),
    ] as [([String], String?)])
    func aCopiedMessagesInstructionsAskForACommitWithoutWaitingForReplies(on: [String], expected: String?) {
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.subtract(["plainReplies", "taskCommits"])
        tools.on.formUnion(on)

        #expect(tools.messageInstructions == expected)
    }
}

private let bothSentences = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit once every comment has its reply."
private let bothMessageSentences = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit the changes."
