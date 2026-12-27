import AppKit
import FilePreviews
import GitCore

/// Opens repos from every route into one window per repo, and shows the Open panel when there is nothing to show.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let notesFolder = NoteSet.folder(besides: SelectionSnapshot.fileURL)
    private static let repliesFolder = ReviewReplies.folder(besides: SelectionSnapshot.fileURL)
    private static let settingsFile = AgentSettings.fileURL(besides: SelectionSnapshot.fileURL)
    private static let screenshotsFolder = Screenshots.folder(besides: SelectionSnapshot.fileURL)
    private static let versionNotesFolder = VersionNotes.folder(besides: SelectionSnapshot.fileURL)
    private static let sitePicturesFolder = SitePictures.folder(besides: SelectionSnapshot.fileURL)
    private static let teamID = UpdateChecker.runningTeamID()

    private var windows: [RepoKey: RepoWindowController] = [:]
    private let selections = SelectionStore()
    private let skills = AgentSkills(
        bundled: Bundle.main.resourceURL!.appendingPathComponent("skills", isDirectory: true), folder: AgentSkills.folder(besides: SelectionSnapshot.fileURL)
    )
    private let agentStatus = AgentStatusStore(folder: AgentSession.folder(besides: SelectionSnapshot.fileURL), settingsFile: AppDelegate.settingsFile)
    private let modes = ModeStore(fileURL: ModeSettings.fileURL(besides: SelectionSnapshot.fileURL))
    private var versionNotesWatcher: VersionNotesWatcher?
    private lazy var keeper = VersionKeeper(
        keptFile: KeptFolders.fileURL(besides: SelectionSnapshot.fileURL), histories: FolderHistory.folderURL, pictures: AppDelegate.sitePicturesFolder,
        runner: { () throws(GitError) -> GitRunner in GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment) },
        isWorking: { [agentStatus] in agentStatus.isWorking(worktree: $0) }, clock: ContinuousClock(), now: Date.init, calendar: .autoupdatingCurrent
    )
    private let pictureTaker = SitePictureTaker()
    private let serverRuns = ServerRuns(records: ServerRuns.recordsURL(besides: SelectionSnapshot.fileURL), shell: .ofUser())
    private let claude = AppDelegate.claudeCommand()
    private let gitTools = GitToolsInstaller()
    private lazy var settingsBridge = SettingsBridge(fileURL: Self.settingsFile, skills: skills, agentStatus: agentStatus, modes: modes, setup: setupServices())
    private lazy var settingsWindow = SettingsWindowController(bridge: settingsBridge)
    private var setupWindow: SetupWindowController?
    // the assistant's reason from before launch opens anything until it shows, so no Open panel shows beside it at launch
    private var pendingSetup: SetupReason?
    private lazy var updates = UpdateChecker(
        feed: UpdateChecker.feed(environment: ProcessInfo.processInfo.environment), current: Self.runningVersion,
        eligibility: Eligibility.check(bundleURL: Bundle.main.bundleURL, teamID: Self.teamID, caskrooms: Eligibility.caskrooms, fileManager: .default),
        defaults: .standard, session: .shared, now: Date.init
    )
    private var updateWindow: UpdateWindowController?
    private var manualUpdateCheck: Task<Void, Never>?
    // the versions an automatic check has shown in this launch
    private var offeredUpdates: Set<AppVersion> = []
    private var updateTimer: Timer?
    // the updated bundle to open once Quit's cleanup is done; set, Quit asks nothing
    private var relaunchURL: URL?
    private var openPanel: NSOpenPanel?
    private var opening = 0

    func applicationWillFinishLaunching(_ notification: Notification) {
        selections.reset()
        installSkills()
        agentStatus.onChange = { [weak self] keys in self?.agentStatusChanged(keys) }
        agentStatus.onTurnEnded = { [weak keeper] worktrees in keeper?.turnEnded(worktrees: worktrees) }
        keeper.onChange = { [weak self] keys in
            for key in keys { self?.windows[key]?.keptVersionsChanged() }
        }
        serverRuns.onEnd = { [weak self] worktree in self?.serverEnded(in: worktree) }
        agentStatus.start()
        watchVersionNotes()
        modes.onChange = { [weak self] in self?.modesChanged() }
        // a window that becomes main while the app is inactive, as when opened in the background, leaves NSApp.mainWindow nil until activation
        for name in [NSWindow.didBecomeMainNotification, NSApplication.didBecomeActiveNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { MainMenu.updateToolItems() }
            }
        }
        // without window tabs, AppKit adds no tab items to the View and Window menus
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make()
        pendingSetup = SetupReason.atLaunch(
            firstLaunch: !FileManager.default.fileExists(atPath: Self.settingsFile.path), needsModeChoice: modes.needsModeChoice, gitMissing: Self.gitMissing()
        )
        // the first launch argument, as in `open Heres.app --args <path>`, is a folder to open
        if let path = CommandLine.arguments.dropFirst().first, !path.hasPrefix("-") {
            open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
        }
    }

    // a first launch writes the default settings, then the assistant shows for the launch's reason
    func applicationDidFinishLaunching(_ notification: Notification) {
        if pendingSetup == .first {
            do throws(GitError) {
                try AgentSettings.reset(Self.settingsFile)
            } catch {
                if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't write its default settings: %@", message) }
            }
        }
        if let reason = pendingSetup { showSetup(reason) }
        pendingSetup = nil
        keeper.start()
        Task { await serverRuns.stopLeftOver() }
        startUpdateChecks()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            if url.isFileURL {
                open(url)
                continue
            }
            do throws(GitError) {
                open(try OpenTarget(url: url))
            } catch {
                showFailure("Heres can't open this link.", error)
            }
        }
    }

    // AppKit asks at launch without documents and on a Dock click without visible windows
    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        windows.isEmpty && opening == 0 && pendingSetup == nil && setupWindow?.isVisible != true
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        openDocument(nil)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        relaunchURL != nil || confirmDiscardingUnsent() ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        serverRuns.stopAllNow()
        selections.deleteFile()
        do throws(GitError) {
            try NoteSet.removeFolder(Self.notesFolder)
        } catch {
            if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't remove its note sets: %@", message) }
        }
        do throws(GitError) {
            try ReviewReplies.removeFolder(Self.repliesFolder)
        } catch {
            if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't remove its agents' replies: %@", message) }
        }
        do {
            try Screenshots.removeFolder(Self.screenshotsFolder)
        } catch {
            NSLog("Heres couldn't remove its screenshots: %@", error.localizedDescription)
        }
        do {
            try PreviewCopies(folder: PreviewCopies.processFolder).deleteAll()
        } catch {
            NSLog("Heres couldn't remove its preview copies: %@", error.localizedDescription)
        }
        if let relaunchURL { Self.relaunch(relaunchURL) }
    }

    /// Shows the Open panel for one folder, or brings it forward when it is already showing.
    @objc func openDocument(_ sender: Any?) {
        if let openPanel {
            openPanel.makeKeyAndOrderFront(nil)
            return
        }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open"
        openPanel = panel
        NSApp.activate()
        panel.begin { [weak self] response in
            MainActor.assumeIsolated {
                self?.openPanel = nil
                if response == .OK, let url = panel.url { self?.open(url) }
            }
        }
    }

    /// Shows the Settings window, or brings it forward when it is already showing.
    @objc func showSettings(_ sender: Any?) {
        settingsWindow.show()
    }

    /// Shows the setup assistant, or brings it forward when it is already showing.
    @objc func showSetupAssistant(_ sender: Any?) {
        showSetup(.menu)
    }

    /// Checks for a newer version and shows every outcome in the update window.
    @objc func checkForUpdates(_ sender: Any?) {
        manualUpdateCheck?.cancel()
        let window = updateWindowController()
        window.show(.checking, automatic: false)
        manualUpdateCheck = Task {
            let state: UpdateState
            do throws(UpdateError) {
                state = try await updates.check().map { .available($0) } ?? .upToDate
            } catch {
                state = .failed(error.message)
            }
            guard !Task.isCancelled else { return }
            manualUpdateCheck = nil
            window.show(state, automatic: false)
        }
    }

    /// Opens the folder an Open Recent item stands for.
    @objc func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        open(url)
    }

    // only Apple's stub without developer tools counts: there is no installer to offer when no git is found at all
    private static func gitMissing() -> Bool {
        do throws(GitError) {
            _ = try GitLocator.find()
            return false
        } catch {
            return error == .developerToolsMissing
        }
    }

    private static var runningVersion: AppVersion {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init) ?? AppVersion("0.0.0")!
    }

    // at launch, then hourly; `checkIfDue` decides whether a check is due
    private func startUpdateChecks() {
        Task { await checkForUpdatesIfDue() }
        updateTimer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                _ = Task { await self?.checkForUpdatesIfDue() }
            }
        }
    }

    private func checkForUpdatesIfDue() async {
        guard let release = await updates.checkIfDue(), !offeredUpdates.contains(release.version), updateWindow?.isVisible != true else { return }
        offeredUpdates.insert(release.version)
        updateWindowController().show(.available(release), automatic: true)
    }

    private func updateWindowController() -> UpdateWindowController {
        if let updateWindow { return updateWindow }
        var install: UpdateInstall?
        if updates.eligibility == .canInstall, let teamID = Self.teamID {
            let installer = UpdateInstaller(
                bundleURL: Bundle.main.bundleURL, current: updates.current, teamID: teamID, session: .shared, verifier: SignatureVerifier()
            )
            install = UpdateInstall(
                installer: installer, confirm: { [weak self] in self?.confirmDiscardingUnsent() ?? false },
                relaunch: { [weak self] in
                    self?.relaunchURL = Bundle.main.bundleURL
                    NSApp.terminate(nil)
                }
            )
        }
        let window = UpdateWindowController(updates: updates, install: install) { [weak self] in
            self?.manualUpdateCheck?.cancel()
            self?.manualUpdateCheck = nil
        }
        updateWindow = window
        return window
    }

    // asked by Quit and before an update's swap; true without unsent comments or when the user discards them
    private func confirmDiscardingUnsent() -> Bool {
        let unsent = windows.values.flatMap(\.unsentPages).sorted { $0.name < $1.name }
        guard !unsent.isEmpty else { return true }
        let alert = NSAlert()
        alert.messageText = "Quit Heres and discard unsent comments?"
        alert.informativeText = unsent.map { "\($0.name): \(RepoWindowController.unsentPhrase($0.count))" }.joined(separator: "\n")
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    // a new instance, since this one still runs; the open request's completion arrives on another queue, so waiting here can't deadlock
    private static func relaunch(_ app: URL) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let requested = DispatchSemaphore(value: 0)
        NSWorkspace.shared.openApplication(at: app, configuration: configuration) { _, error in
            if let error { NSLog("Heres couldn't open its update: %@", error.localizedDescription) }
            requested.signal()
        }
        if requested.wait(timeout: .now() + 5) == .timedOut { NSLog("Heres asked macOS to open its update and heard nothing back within 5 seconds.") }
    }

    private func showSetup(_ reason: SetupReason) {
        let window = setupWindow ?? SetupWindowController(bridge: settingsBridge)
        setupWindow = window
        window.show(reason: reason)
    }

    private static func claudeCommand() -> ClaudeCommand {
        let home = FileManager.default.homeDirectoryForCurrentUser, environment = ProcessInfo.processInfo.environment
        let helpers = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers", isDirectory: true)
        return ClaudeCommand(candidates: ClaudeCode.candidates(home: home)) {
            ProcessClaudeRunner(executable: $0, helpers: helpers, home: home, environment: environment)
        }
    }

    private func setupServices() -> SetupServices {
        SetupServices(
            gitCandidates: GitLocator.defaultCandidates, developerTools: .system, bundleURL: Bundle.main.bundleURL,
            home: FileManager.default.homeDirectoryForCurrentUser, claudeCandidates: claude.candidates, claudeRunner: claude.runner,
            gitTools: gitTools, pasteboard: .general, openFolder: { [weak self] in self?.openDocument(nil) },
            confirm: { [modes] plan, window in await SettingsBridge.confirmConnect(plan, tools: modes.defaultTools, window: window) },
            updates: updates, checkForUpdates: { [weak self] in self?.checkForUpdates(nil) },
            findClaudeApp: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeAppState.bundleIdentifier) },
            open: { file, app in _ = try await NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) })
    }

    private func installSkills() {
        let links: Bool
        do throws(GitError) {
            links = (try AgentSettings.read(from: Self.settingsFile) ?? .defaults).links
        } catch {
            links = AgentSettings.defaults.links
            if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't read its settings and uses the default links: %@", message) }
        }
        skills.install(links: links)
    }

    // any change can reach any repository, through the default mode or a mode's tools
    private func modesChanged() {
        for window in windows.values { window.modeChanged() }
        MainMenu.updateToolItems()
    }

    private func serverEnded(in worktree: RepoKey) {
        for window in windows.values { window.page(for: worktree)?.send(.serversChanged) }
    }

    private func watchVersionNotes() {
        do {
            try FileManager.default.createDirectory(at: Self.versionNotesFolder, withIntermediateDirectories: true)
        } catch {
            NSLog("Heres couldn't create %@ to watch the notes agents keep: %@", Self.versionNotesFolder.path, error.localizedDescription)
            return
        }
        let watcher = VersionNotesWatcher(folder: Self.versionNotesFolder) { [weak self] change in self?.versionNotesChanged(change) }
        guard watcher.start() else {
            NSLog("Heres couldn't watch %@ for the notes agents keep.", Self.versionNotesFolder.path)
            return
        }
        versionNotesWatcher = watcher
    }

    private func versionNotesChanged(_ change: VersionNotesChange) {
        for (key, window) in windows {
            if case .repositories(let ids) = change, !ids.contains(KeptVersions.folderID(key)) { continue }
            window.versionNotesChanged()
        }
    }

    private func agentStatusChanged(_ keys: Set<RepoKey>) {
        for key in keys { windows[key]?.agentStatusChanged() }
        NSApp.dockTile.badgeLabel = agentStatus.badgeLabel
    }

    private func open(_ folder: URL) {
        do throws(GitError) {
            open(try OpenTarget(folder: folder, commit: nil, file: nil))
        } catch {
            showFailure("Heres can't open “\(folder.lastPathComponent)”.", error)
        }
    }

    private func open(_ target: OpenTarget) {
        if let id = target.replies {
            showReplies(id, in: target.folder)
            return
        }
        let notes: NoteSet?
        do throws(GitError) {
            notes = try target.notes.map { (id) throws(GitError) in try NoteSet.take(id, from: Self.notesFolder) }
        } catch {
            showFailure("Heres can't show these notes.", error)
            return
        }
        opening += 1
        Task {
            defer { opening -= 1 }
            do throws(GitError) {
                let runner = GitRunner(git: try GitLocator.find(), environment: ProcessInfo.processInfo.environment)
                // git is found now, if it was missing at launch
                keeper.start()
                guard let client = try await client(for: target.folder, runner: runner) else { return }
                let page = show(client, background: target.background)
                if let notes {
                    page.showNotes(notes)
                } else if target.commit != nil || target.uncommitted {
                    page.navigate(to: target)
                }
            } catch .developerToolsMissing {
                showGitMissing()
            } catch {
                showFailure("Heres can't open “\(target.folder.lastPathComponent)”.", error)
            }
        }
    }

    // nil when the user chose not to open a folder outside any repository
    private func client(for folder: URL, runner: GitRunner) async throws(GitError) -> GitClient? {
        let opened: Result<GitClient, GitError>
        do throws(GitError) {
            opened = .success(try await GitClient.open(folder, runner: runner))
        } catch {
            opened = .failure(error)
        }
        let openError: GitError? = if case .failure(let error) = opened { error } else { nil }
        switch FolderOpening.decide(folder, openError: openError, histories: FolderHistory.folderURL) {
        case .repository, .notAFolder: return try opened.get()
        case .history: return try await GitClient.open(folder, runner: runner, histories: FolderHistory.folderURL)
        case .ask: return await askToKeep(URL(fileURLWithPath: RepoKey(root: folder.path).path, isDirectory: true), runner: runner)
        }
    }

    // the question, in the default mode's words, then the history or repository it asked for; nil when cancelled or failed
    private func askToKeep(_ folder: URL, runner: GitRunner) async -> GitClient? {
        let tools = modes.defaultTools, name = folder.lastPathComponent
        let question = AppWords.folderQuestion(folder: name, tools)
        let alert = NSAlert()
        alert.messageText = question.message
        alert.informativeText = question.detail
        alert.addButton(withTitle: question.keep)
        alert.addButton(withTitle: question.startTracking)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApp.activate()
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            do throws(GitError) {
                return try await keeper.keepHistory(of: folder)
            } catch {
                showFailure(AppWords.text(.keepFolderFailed, tools, ["name": name]), error)
                return nil
            }
        case .alertSecondButtonReturn:
            return await startTracking(folder, runner: runner, tools: tools)
        default:
            return nil
        }
    }

    // keeps versions of the new repository when the default mode has Heres' versions on
    private func startTracking(_ folder: URL, runner: GitRunner, tools: ResolvedTools) async -> GitClient? {
        let question = AppWords.startTrackingQuestion(folder: folder.lastPathComponent, versions: nil, tools)
        let alert = NSAlert()
        alert.messageText = question.message
        alert.informativeText = question.detail
        alert.addButton(withTitle: question.button)
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let client: GitClient
        do throws(GitError) {
            client = try await GitClient.initRepository(folder, runner: runner)
        } catch {
            showFailure("Heres couldn't start tracking “\(folder.lastPathComponent)”.", error)
            return nil
        }
        guard tools.isActive("keptVersions") else { return client }
        do throws(GitError) {
            try await keeper.setKeeps(true, client: client)
        } catch {
            showFailure("Heres couldn't keep versions of “\(folder.lastPathComponent)”.", error)
        }
        return client
    }

    private func showReplies(_ id: UUID, in folder: URL) {
        let replies: ReviewReplies
        do throws(GitError) {
            replies = try ReviewReplies.take(id, from: Self.repliesFolder)
        } catch {
            showFailure("Heres can't show your agent's replies.", error)
            return
        }
        let worktree = RepoKey(root: folder.path)
        guard let page = windows.values.lazy.compactMap({ $0.page(for: worktree) }).first else {
            showFailure("Heres can't show your agent's replies.", message: "The review's window is closed.")
            return
        }
        page.showReplies(replies)
    }

    private func show(_ client: GitClient, background: Bool) -> WorktreePage {
        let key = RepoKey(root: client.repo.commonDir)
        let page: WorktreePage
        if let existing = windows[key] {
            page = existing.show(client)
            if !background { existing.showWindow(nil) }
        } else {
            let controller = RepoWindowController(
                client: client, selections: selections, agentStatus: agentStatus, modes: modes, keeper: keeper,
                pictureTaker: pictureTaker, runs: serverRuns, claude: claude,
                showRepository: { [weak self] repository in _ = self?.show(repository, background: false) }
            ) { [weak self] key in
                self?.windows[key] = nil
            }
            windows[key] = controller
            page = controller.show(client)
            controller.open(background: background)
        }
        if !background { NSApp.activate() }
        NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: client.repo.root, isDirectory: true))
        return page
    }

    // offers Apple's installer; once it is requested, Settings shows
    private func showGitMissing() {
        let tools = modes.defaultTools
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = AppWords.text(.gitMissing, tools)
        alert.informativeText = AppWords.text(.gitMissingDetail, tools)
        alert.addButton(withTitle: AppWords.text(.installGitTools, tools))
        alert.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        NSApp.activate()
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        Task {
            do throws(SetupError) {
                try await gitTools.request()
                showSettings(nil)
            } catch {
                showFailure("Heres couldn't open Apple's installer.", message: error.message)
            }
        }
    }

    private func showFailure(_ title: String, _ error: GitError) {
        var message: String?
        if case .failure(_, let text) = BridgeReply(error) { message = text }
        showFailure(title, message: message)
    }

    private func showFailure(_ title: String, message: String?) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        if let message { alert.informativeText = message }
        NSApp.activate()
        alert.runModal()
    }
}
