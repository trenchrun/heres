import GitCore

/// A text of the app's that differs by the Words tool: a menu title or an alert's text.
enum AppText: String, CaseIterable, Sendable {
    case repositoryMenu, fetch, pull, getLatest, switchBranch, newBranch, toggleDiffLayout, toggleUncommitted
    case leaveCommit, leaveCommits, leaveCommitDetail, leaveCommitsDetail, bringChangesDetail
    case removeWorktree, removeWorktreeDetail, modeFailed, refreshOffWorktree, refreshOffRepository
    case getBackAll, getBackAllDetail, getBackFile, getBackFileDetail, getBackSetsAside, getBackKeeps, getBackButton
    case connectClaude, connectClaudeMarketplace, connectClaudeInstall, connectClaudeUpdate, connectClaudeEnable, connectClaudeDetail
    case connectButton, reconnectButton, gitMissing, gitMissingDetail, installGitTools
    case keepVersionsItem, keepVersions, keepVersionsDetail, keepVersionsButton, stopVersions, stopVersionsDetail, stopVersionsButton
    case folderQuestionDetail, startTrackingWithGit, keepFolderFailed, stopHistoryDetail
    case startTracking, startTrackingDetail, startTrackingVersion, startTrackingVersions, startTrackingButton
    case startServer, startServerUnnamed, startServerDetail, startServerButton
}

/// The app's two vocabularies; each text is a template with {placeholders}.
enum AppWords {
    static let gitTerms: [AppText: String] = [
        .repositoryMenu: "Repository",
        .fetch: "Fetch",
        .pull: "Pull",
        .getLatest: "Get Latest",
        .switchBranch: "Switch Branch…",
        .newBranch: "New Branch…",
        .toggleDiffLayout: "Toggle Side-by-Side Diff",
        .toggleUncommitted: "Toggle Uncommitted Changes",
        .leaveCommit: "Leave 1 commit behind?",
        .leaveCommits: "Leave {count} commits behind?",
        .leaveCommitDetail: "HEAD is detached, and no branch, tag or remote branch contains it. The reflog still reaches it.",
        .leaveCommitsDetail: "HEAD is detached, and no branch, tag or remote branch contains them. The reflog still reaches them.",
        .bringChangesDetail: "{message}\n\nBring Changes stashes them, switches, and restores them on {name}. "
            + "If they conflict, the files are marked and the stash keeps a copy.",
        .removeWorktree: "Remove the worktree “{name}”?",
        .removeWorktreeDetail: "Its folder {folder} is deleted, git-ignored files such as .env and build output included. Its branch is kept.",
        .modeFailed: "Heres couldn't change this repository's mode.",
        .refreshOffWorktree: "Automatic refresh is off for this worktree.",
        .refreshOffRepository: "Automatic refresh is off for this repository.",
        .getBackAll: "Restore files from {label}?",
        .getBackAllDetail: "Tracked files in “{folder}” change to match this commit, staged.",
        .getBackFile: "Restore {file} from {label}?",
        .getBackFileDetail: "{file} changes to match this commit, staged.",
        .getBackSetsAside: "Uncommitted changes are stashed first, and Undo brings them back.",
        .getBackKeeps: "The files as they are now are kept as a Heres version first, and Undo brings them back.",
        .getBackButton: "Restore",
        .connectClaude: "Connect Claude Code to Heres?",
        .connectClaudeMarketplace: "Claude Code adds the heres marketplace from GitHub (trenchrun/heres).",
        .connectClaudeInstall: "It installs the plugin heres@heres for all projects.",
        .connectClaudeUpdate: "It updates the plugin heres@heres for all projects.",
        .connectClaudeEnable: "It enables heres@heres.",
        .connectClaudeDetail: "It runs the plugin's command, which links the plugin to this copy of Heres:\n\n{command}\n\n"
            + "Each new Claude Code session then gets Heres' skill, commands, hooks and MCP tools. Heres changes nothing else.",
        .connectButton: "Connect",
        .reconnectButton: "Reconnect",
        .gitMissing: "Git isn't installed.",
        .gitMissingDetail: "Heres needs git, which comes with Apple's Command Line Developer Tools. Install Command Line Tools opens Apple's installer: "
            + "click Install, agree to the license, and wait while macOS downloads them. Xcode isn't needed. Homebrew's git (brew install git) works too.",
        .installGitTools: "Install Command Line Tools…",
        .keepVersionsItem: "Keep Versions of This Folder",
        .keepVersions: "Keep versions of “{name}”?",
        .keepVersionsDetail: "Heres saves a version in the repository's .git whenever its files settle and after each Claude turn, "
            + "without changing the files, the index or the branch. Git tools that show every ref, such as git log --all, list these versions.",
        .keepVersionsButton: "Keep Versions",
        .stopVersions: "Stop keeping versions of “{name}”?",
        .stopVersionsDetail: "Heres stops, and deletes the {versions} it kept under refs/heres/. Commits made by you or an agent stay.",
        .stopVersionsButton: "Stop and Delete",
        .folderQuestionDetail: "Heres can keep a version of this folder each time its files settle, in its own folder, without changing anything in yours. "
            + "Start Tracking creates a Git repository in a hidden .git folder in it instead, which agents and GitHub can use.",
        .startTrackingWithGit: "Start Tracking with Git…",
        .keepFolderFailed: "Heres can't keep versions of “{name}”.",
        .stopHistoryDetail: "Heres deletes the {versions} it kept of this folder. The folder and its files don't change.",
        .startTracking: "Start tracking “{name}” with Git?",
        .startTrackingDetail: "Heres runs git init, which creates a repository without commits in a hidden .git folder in “{name}”, "
            + "which agents and GitHub can use.",
        .startTrackingVersion: "The 1 version Heres kept comes along, under refs/heres/, and Heres goes on keeping versions of it.",
        .startTrackingVersions: "The {count} versions Heres kept come along, under refs/heres/, and Heres goes on keeping versions of it.",
        .startTrackingButton: "Start Tracking",
        .startServer: "Start “{name}”?",
        .startServerUnnamed: "Start this site's server?",
        .startServerDetail: "Heres runs this in “{folder}”:\n\n{command}\n\n"
            + "It runs this project's own code on your Mac, which may write files in the folder. "
            + "Heres stops it when this window closes, and asks again only if .claude/launch.json changes the command.",
        .startServerButton: "Start",
    ]

    static let plainWords: [AppText: String] = [
        .repositoryMenu: "Folder",
        .fetch: "Check for New Versions",
        .pull: "Get New Versions",
        .getLatest: "Get Latest",
        .switchBranch: "Switch Draft…",
        .newBranch: "New Draft…",
        .toggleDiffLayout: "Toggle Side-by-Side Changes",
        .toggleUncommitted: "Toggle Unsaved Changes",
        .leaveCommit: "Leave 1 version behind?",
        .leaveCommits: "Leave {count} versions behind?",
        .leaveCommitDetail: "The folder isn't on a draft, and no draft or tag, here or in the online copy, holds this version. "
            + "Git's record of recent versions still reaches it.",
        .leaveCommitsDetail: "The folder isn't on a draft, and no draft or tag, here or in the online copy, holds these versions. "
            + "Git's record of recent versions still reaches them.",
        .bringChangesDetail: "{message}\n\nBring Changes sets them aside, switches, and puts them back on {name}. "
            + "If they clash, the files are marked and a set-aside copy is kept.",
        .removeWorktree: "Remove the draft's folder “{name}”?",
        .removeWorktreeDetail: "Its folder {folder} is deleted, with the files no version holds, such as .env and build output. Its draft is kept.",
        .modeFailed: "Heres couldn't change this folder's mode.",
        .refreshOffWorktree: "Automatic refresh is off for this draft's folder.",
        .refreshOffRepository: "Automatic refresh is off for this folder.",
        .getBackAll: "Get back the version {label}?",
        .getBackAllDetail: "The files in “{folder}” change to how they were in this version.",
        .getBackFile: "Get back {file} as it was in {label}?",
        .getBackFileDetail: "{file} changes to how it was in this version.",
        .getBackSetsAside: "Changes not saved as a version yet are set aside first, and Undo puts them back.",
        .getBackKeeps: "Your files as they are now are kept as a version first, and Undo puts them back.",
        .getBackButton: "Get Back",
        .connectClaude: "Connect Claude to Heres?",
        .connectClaudeMarketplace: "Claude Code adds the Heres plugin's listing from GitHub (trenchrun/heres).",
        .connectClaudeInstall: "It installs Heres' plugin for all your projects.",
        .connectClaudeUpdate: "It updates Heres' plugin for all your projects.",
        .connectClaudeEnable: "It turns Heres' plugin on.",
        .connectClaudeDetail: "It runs the plugin's command, which links the plugin to this copy of Heres:\n\n{command}\n\n"
            + "This lets Claude read your comments and show what it's doing in Heres, from each new Claude Code session. Heres changes nothing else.",
        .connectButton: "Connect",
        .reconnectButton: "Reconnect",
        .gitMissing: "Heres needs a free download from Apple.",
        .gitMissingDetail: "Heres needs a free download from Apple to read your folder's history. Install Command Line Tools opens Apple's installer: "
            + "click Install, agree to the license, and wait while your Mac downloads it, which can take several minutes. Xcode isn't needed.",
        .installGitTools: "Install Command Line Tools…",
        .keepVersionsItem: "Keep Versions of This Folder",
        .keepVersions: "Keep versions of “{name}”?",
        .keepVersionsDetail: "Heres saves a version in the folder's hidden .git folder whenever its files settle and after each Claude turn, "
            + "without changing your files or drafts. Other apps that show all of Git's history list these versions too.",
        .keepVersionsButton: "Keep Versions",
        .stopVersions: "Stop keeping versions of “{name}”?",
        .stopVersionsDetail: "Heres stops, and deletes the {versions} it kept. Versions saved by you or an agent stay.",
        .stopVersionsButton: "Stop and Delete",
        .folderQuestionDetail: "Heres can keep a version of this folder each time its files settle, in its own folder, without changing anything in yours. "
            + "Start Tracking creates a hidden .git folder in it instead, which agents and GitHub can use.",
        .startTrackingWithGit: "Start Tracking with Git…",
        .keepFolderFailed: "Heres can't keep versions of “{name}”.",
        .stopHistoryDetail: "Heres deletes the {versions} it kept of this folder. The folder and its files don't change.",
        .startTracking: "Start tracking “{name}” with Git?",
        .startTrackingDetail: "Heres creates a hidden .git folder in “{name}”, which agents and GitHub can use.",
        .startTrackingVersion: "The 1 version Heres kept comes along, and Heres goes on keeping versions of it.",
        .startTrackingVersions: "The {count} versions Heres kept come along, and Heres goes on keeping versions of it.",
        .startTrackingButton: "Start Tracking",
        .startServer: "Start “{name}”?",
        .startServerUnnamed: "Start this site's server?",
        .startServerDetail: "Heres runs this in “{folder}”:\n\n{command}\n\n"
            + "It runs this project's own code on your Mac, which may write files in the folder. "
            + "Heres stops it when this window closes, and asks again only if .claude/launch.json changes the command.",
        .startServerButton: "Start",
    ]

    /// The table for a repository's tools: plain words while plainWords is chosen, else git terms, as for no window.
    static func table(_ tools: ResolvedTools?) -> [AppText: String] {
        tools?.choices[.words] == "plainWords" ? plainWords : gitTerms
    }

    /// Fills a template's {placeholders} in one pass, leaving a placeholder without a value as it is.
    static func fill(_ template: String, _ values: [String: String]) -> String {
        template.replacing(/\{(\w+)\}/) { match in values[String(match.output.1)] ?? String(match.output.0) }
    }

    /// Get back's question: its title, and its detail with the set-aside line when it applies and the agent line when a session works in the folder.
    static func getBackQuestion(_ question: GetBackQuestion, label: String, folder: String, _ tools: ResolvedTools?) -> (message: String, detail: String) {
        let message: String, setAside = text(question.keeps ? .getBackKeeps : .getBackSetsAside, tools)
        var detail: [String]
        switch question.scope {
        case .all:
            message = text(.getBackAll, tools, ["label": label])
            detail = [text(.getBackAllDetail, tools, ["folder": folder]), setAside]
        case .file(let path):
            message = text(.getBackFile, tools, ["file": path.value, "label": label])
            detail = [text(.getBackFileDetail, tools, ["file": path.value])]
            if question.setsAside { detail.append(setAside) }
        }
        if question.agentSession { detail.append("A Claude Code session is working in “\(folder)”.") }
        return (message, detail.joined(separator: " "))
    }

    /// Connect's question: its title, its detail with a line for each change the plan makes and the command in full, and its button.
    static func connectQuestion(_ plan: ConnectPlan, command: String, _ tools: ResolvedTools?) -> (message: String, detail: String, button: String) {
        var detail: [String] = []
        if plan.addsMarketplace { detail.append(text(.connectClaudeMarketplace, tools)) }
        detail.append(text(plan.installed ? .connectClaudeUpdate : .connectClaudeInstall, tools))
        if plan.enables { detail.append(text(.connectClaudeEnable, tools)) }
        detail.append(text(.connectClaudeDetail, tools, ["command": command]))
        return (text(.connectClaude, tools), detail.joined(separator: " "), text(plan.installed ? .reconnectButton : .connectButton, tools))
    }

    /// The sheet that turns on keeping versions of a folder: its title, detail and button.
    static func keepVersionsQuestion(folder: String, _ tools: ResolvedTools?) -> (message: String, detail: String, button: String) {
        (text(.keepVersions, tools, ["name": folder]), text(.keepVersionsDetail, tools), text(.keepVersionsButton, tools))
    }

    /// The sheet that turns off keeping versions of a folder, with the count of versions it deletes: its title, detail and button.
    static func stopVersionsQuestion(folder: String, count: Int, _ tools: ResolvedTools?) -> (message: String, detail: String, button: String) {
        let versions = count == 1 ? "1 version" : "\(count) versions"
        return (text(.stopVersions, tools, ["name": folder]), text(.stopVersionsDetail, tools, ["versions": versions]), text(.stopVersionsButton, tools))
    }

    /// The sheet before a server's command first runs, naming the command and its folder in the worktree: its title, detail and button.
    static func startServerQuestion(
        name: String?, command: LaunchCommand, worktree: String, _ tools: ResolvedTools?
    ) -> (message: String, detail: String, button: String) {
        let folder = command.folder.isEmpty ? worktree : "\(worktree)/\(command.folder)"
        return (
            name.map { text(.startServer, tools, ["name": $0]) } ?? text(.startServerUnnamed, tools),
            text(.startServerDetail, tools, ["folder": folder, "command": command.text]), text(.startServerButton, tools)
        )
    }

    /// The question when opening a folder outside any repository: its title, detail, and the Keep Versions and Start Tracking buttons.
    static func folderQuestion(folder: String, _ tools: ResolvedTools?) -> (message: String, detail: String, keep: String, startTracking: String) {
        (text(.keepVersions, tools, ["name": folder]), text(.folderQuestionDetail, tools), text(.keepVersionsButton, tools), text(.startTrackingWithGit, tools))
    }

    /// The sheet before Start tracking a folder, with the count of its history's versions when it has one: its title, detail and button.
    static func startTrackingQuestion(folder: String, versions: Int?, _ tools: ResolvedTools?) -> (message: String, detail: String, button: String) {
        var detail = [text(.startTrackingDetail, tools, ["name": folder])]
        if let versions { detail.append(text(versions == 1 ? .startTrackingVersion : .startTrackingVersions, tools, ["count": String(versions)])) }
        return (text(.startTracking, tools, ["name": folder]), detail.joined(separator: " "), text(.startTrackingButton, tools))
    }

    /// The sheet before deleting a folder's history, with the count of its versions: its title, detail and button.
    static func stopHistoryQuestion(folder: String, count: Int, _ tools: ResolvedTools?) -> (message: String, detail: String, button: String) {
        let versions = count == 1 ? "1 version" : "\(count) versions"
        return (text(.stopVersions, tools, ["name": folder]), text(.stopHistoryDetail, tools, ["versions": versions]), text(.stopVersionsButton, tools))
    }

    /// A text from the table for `tools`, filled from `values`.
    static func text(_ text: AppText, _ tools: ResolvedTools?, _ values: [String: String] = [:]) -> String {
        fill(table(tools)[text] ?? "", values)
    }
}
