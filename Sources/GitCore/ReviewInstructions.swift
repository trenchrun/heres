/// The sentences a review's instructions hold for Plain replies and Task commits.
public enum ReviewInstructions {
    public static let plainReplies = "The user asks for replies in plain words, without code, file names or git terms."
    public static let taskCommits = "The user asks you to commit once every comment has its reply."
}

extension ResolvedTools {
    /// Plain replies' sentence, then Task commits', joined by a space, for the tools on; nil when neither is on.
    public var reviewInstructions: String? {
        let sentences = [("plainReplies", ReviewInstructions.plainReplies), ("taskCommits", ReviewInstructions.taskCommits)]
            .filter { on.contains($0.0) }.map(\.1)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}
