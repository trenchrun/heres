/// The message that has a Claude Code cloud session set its repository up for Heres, and the `CLAUDE.md` section it adds.
public enum CloudSetup {
    public static let section = """
        ## Cloud sessions

        This section applies only to Claude Code cloud sessions. The user reviews the work in Heres, their Git client, one version per task. \
        Commit after each task and push the branch. The commit's subject, under 60 characters, says in plain words what changed, as the \
        project's users would see it; its body says the same in one to three sentences, without code terms. When you can choose the branch's \
        name, use `claude/` and a few plain words, such as `claude/new-pricing-page`.
        """
    /// The request, then the section in a fenced block.
    public static let message = """
        Add the section below to this repository's CLAUDE.md, creating the file if there is none and leaving the rest of it as it is. \
        If it already has a "Cloud sessions" section, replace that one. Change nothing else, then commit and push it.

        ```markdown
        \(section)
        ```
        """
}
