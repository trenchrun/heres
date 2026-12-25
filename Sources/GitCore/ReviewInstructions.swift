/// The sentences a review's or a copied message's instructions hold for Plain replies and Task commits.
public enum ReviewInstructions {
    public static let plainReplies = "The user asks for replies in plain words, without code, file names or git terms."
    public static let taskCommits = "The user asks you to commit once every comment has its reply."
    /// Task commits' sentence in a copied message, whose replies the commits themselves carry.
    public static let messageCommits = "The user asks you to commit the changes."
}

extension ResolvedTools {
    /// Plain replies' sentence, then Task commits', joined by a space, for the tools on; nil when neither is on.
    public var reviewInstructions: String? {
        instructions(commits: ReviewInstructions.taskCommits)
    }

    /// The same for Copy as message, whose Task commits sentence doesn't wait for replies.
    public var messageInstructions: String? {
        instructions(commits: ReviewInstructions.messageCommits)
    }

    private func instructions(commits: String) -> String? {
        let sentences = [("plainReplies", ReviewInstructions.plainReplies), ("taskCommits", commits)].filter { on.contains($0.0) }.map(\.1)
        return sentences.isEmpty ? nil : sentences.joined(separator: " ")
    }
}
