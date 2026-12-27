import Foundation
import GitCore
import Testing
@testable import Heres

private func server(
    _ state: SiteServer.State, name: String? = "web", port: Int = 3000, instance: String? = "5:50", attaches: Bool = false, run: UUID? = nil
) -> SiteServer {
    SiteServer(name: name, origin: ServerOrigin(localPort: port), state: state, place: "", instance: instance, attaches: attaches, run: run)
}

@Suite struct ServerAnswersTests {
    @Test(arguments: [
        (200, "text/html", true), (200, "text/html; charset=utf-8", true), (200, "Text/HTML ;charset=utf-8", true), (200, "application/xhtml+xml", true),
        (404, "text/html", true), (500, "text/html; charset=utf-8", true), (302, nil, true), (308, "text/plain", true), (200, "application/json", false),
        (200, "text/plain", false), (200, "text/html-sandboxed", false), (400, "text/plain", false), (200, nil, false), (304, nil, false), (204, "", false),
    ] as [(Int, String?, Bool)])
    func anHTMLPageAtAnyStatusOrARedirectCountsAsHTML(status: Int, contentType: String?, expected: Bool) {
        #expect(ServerAnswers.isHTML(status: status, contentType: contentType) == expected)
    }

    @Test(arguments: [(SiteServer.State.running, true), (.notRunning, true), (.otherWorktree, false), (.elsewhere, false)])
    func onlyRunningServersAndPortsWithoutASeenProcessAreAsked(state: SiteServer.State, asked: Bool) {
        #expect(ServerAnswers.asks(server(state)) == asked)
    }

    @Test func aServerHeresStartedIsAskedOnceItListens() {
        #expect(!ServerAnswers.asks(server(.notRunning, instance: nil, run: UUID())))
        #expect(ServerAnswers.asks(server(.running, run: UUID())))
    }

    @Test(arguments: [true, false])
    func anAnswerIsKeptWhileTheSameProcessesListen(html: Bool) {
        var answers = ServerAnswers()

        answers.keep([(server(.running), html)])

        #expect(answers.kept(for: server(.running)) == html)
        #expect(answers.kept(for: server(.running, instance: "6:60")) == nil)
        #expect(answers.kept(for: server(.running, port: 3001)) == nil)
    }

    @Test func noAnswerIsAskedForAgain() {
        var answers = ServerAnswers()

        answers.keep([(server(.running), nil)])

        #expect(answers.kept(for: server(.running)) == nil)
    }

    @Test func anAnswerWithoutASeenProcessIsAskedForAgain() {
        var answers = ServerAnswers()

        answers.keep([(server(.notRunning, instance: nil), true)])

        #expect(answers.kept(for: server(.notRunning, instance: nil)) == nil)
    }

    @Test func aServerThatStoppedIsForgotten() {
        var answers = ServerAnswers()
        answers.keep([(server(.running), true)])

        answers.keep([(server(.running, port: 3001), true)])

        #expect(answers.kept(for: server(.running)) == nil)
    }

    @Test(arguments: [(true, SiteServer.State.running), (false, .elsewhere)])
    func anEntryThatAnswersWithoutASeenProcessRunsWhenItAttachesElseIsElsewhere(attaches: Bool, state: SiteServer.State) {
        let quiet = server(.notRunning, instance: nil, attaches: attaches)

        #expect(ServerAnswers.settled(quiet, html: false) == server(state, instance: nil, attaches: attaches))
        #expect(ServerAnswers.settled(quiet, html: nil) == quiet)
    }

    @Test func aSettledServerKeepsItsCommandAndRun() {
        let command = LaunchCommand(program: "npm", arguments: ["run", "dev"], folder: "", environment: [:], fixedPort: false), run = UUID()
        let launch = LaunchServer(name: "web", origin: ServerOrigin(localPort: 3000), attaches: false, command: command)
        let quiet = SiteServer(
            name: "web", origin: launch.origin, state: .notRunning, place: nil, instance: nil, attaches: false, launch: launch, run: run
        )

        let settled = ServerAnswers.settled(quiet, html: true)

        #expect(settled?.launch == launch)
        #expect(settled?.run == run)
    }

    @Test func anUnnamedServerWithoutHTMLThatHeresStartedStays() {
        let started = server(.running, name: nil, run: UUID())

        #expect(ServerAnswers.settled(started, html: false) == started)
    }

    @Test func onlyAnUnnamedServerWithoutHTMLIsLeftOut() {
        #expect(ServerAnswers.settled(server(.running, name: nil), html: false) == nil)
        #expect(ServerAnswers.settled(server(.running, name: nil), html: nil) == server(.running, name: nil))
        #expect(ServerAnswers.settled(server(.running), html: false) == server(.running))
    }
}
