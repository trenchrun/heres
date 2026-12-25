import Testing
import GitCore

@Suite struct CloudSetupTests {
    @Test func theSectionStaysWithinItsCap() {
        #expect(CloudSetup.section.count <= AgentCosts.cloudSection)
    }

    @Test func theSectionAppliesOnlyToCloudSessionsUnderItsOwnHeading() {
        #expect(CloudSetup.section.hasPrefix("## Cloud sessions\n\nThis section applies only to Claude Code cloud sessions. "))
    }

    @Test func theMessageEndsWithTheSectionInAMarkdownBlock() {
        #expect(CloudSetup.message.hasSuffix("\n\n```markdown\n\(CloudSetup.section)\n```"))
    }

    @Test func theMessageAsksForTheSectionAloneReplacingAnEarlierOne() {
        #expect(CloudSetup.message.hasPrefix("Add the section below to this repository's CLAUDE.md, creating the file if there is none"))
        #expect(CloudSetup.message.contains("If it already has a \"Cloud sessions\" section, replace that one. Change nothing else, then commit and push it."))
    }
}
