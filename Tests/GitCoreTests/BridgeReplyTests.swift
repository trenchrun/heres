import Testing
import GitCore

@Suite struct BridgeReplyTests {
    @Test func aGitResponseRepliesWithItsOutputsAndLimit() {
        let reply = BridgeReply.git(GitResponse(outputs: ["log": "abc\u{0}"], limit: 50_000))

        #expect(reply.json == .object(["ok": .bool(true), "data": .object(["log": .string("abc\u{0}"), "limit": .number(50_000)])]))
    }

    @Test func aResponseWithoutALimitHasNoLimit() {
        let reply = BridgeReply.git(GitResponse(outputs: ["show": "x"]))

        #expect(reply.json == .object(["ok": .bool(true), "data": .object(["show": .string("x")])]))
    }

    @Test(arguments: [
        (GitError.invalidRequest(field: "hash", reason: "is missing"), "invalidRequest"),
        (GitError.gitNotFound(searched: ["/usr/bin/git"]), "gitNotFound"),
        (GitError.notARepository(path: "/tmp"), "notARepository"),
        (GitError.bareRepository(path: "/tmp/a.git"), "bareRepository"),
        (GitError.timeout, "timeout"),
        (GitError.outputTooLarge, "outputTooLarge"),
        (GitError.failed(exitCode: 128, stderr: "fatal: bad revision"), "gitFailed"),
        (GitError.contentsNotDownloaded, "contentsNotDownloaded"),
    ])
    func anErrorRepliesWithItsCode(error: GitError, code: String) {
        guard case .object(let reply) = BridgeReply(error).json, case .object(let detail) = reply["error"] else {
            Issue.record("expected an error object")
            return
        }

        #expect(reply["ok"] == .bool(false))
        #expect(detail["code"] == .string(code))
    }

    @Test func aFailedCommandsMessageIsItsStderr() {
        #expect(BridgeReply(.failed(exitCode: 128, stderr: "fatal: bad revision")) == .failure(code: "gitFailed", message: "fatal: bad revision"))
    }

    @Test func contentsNotDownloadedSaysTheyNeedDownloadingFromTheRemote() {
        #expect(BridgeReply(.contentsNotDownloaded) == .failure(
            code: "contentsNotDownloaded", message: "This partial clone doesn't have these files' contents yet; they need downloading from its remote."
        ))
    }
}
