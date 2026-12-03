import AppKit
import GitCore

/// Opens repos from every route into one window per repo, and shows the Open panel when there is nothing to show.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private static let notesFolder = NoteSet.folder(besides: SelectionSnapshot.fileURL)

    private var windows: [RepoKey: RepoWindowController] = [:]
    private let selections = SelectionStore()
    private var openPanel: NSOpenPanel?
    private var opening = 0

    func applicationWillFinishLaunching(_ notification: Notification) {
        selections.reset()
        // without window tabs, AppKit adds no tab items to the View and Window menus
        NSWindow.allowsAutomaticWindowTabbing = false
        NSApp.mainMenu = MainMenu.make()
        // the first launch argument, as in `open Heres.app --args <path>`, is a folder to open
        if let path = CommandLine.arguments.dropFirst().first, !path.hasPrefix("-") {
            open(URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true))
        }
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
        windows.isEmpty && opening == 0
    }

    func applicationOpenUntitledFile(_ sender: NSApplication) -> Bool {
        openDocument(nil)
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        selections.deleteFile()
        do throws(GitError) {
            try NoteSet.removeFolder(Self.notesFolder)
        } catch {
            if case .failure(_, let message) = BridgeReply(error) { NSLog("Heres couldn't remove its note sets: %@", message) }
        }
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

    /// Opens the folder an Open Recent item stands for.
    @objc func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        open(url)
    }

    private func open(_ folder: URL) {
        do throws(GitError) {
            open(try OpenTarget(folder: folder, commit: nil, file: nil))
        } catch {
            showFailure("Heres can't open “\(folder.lastPathComponent)”.", error)
        }
    }

    private func open(_ target: OpenTarget) {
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
                let controller = show(try await GitClient.open(target.folder, runner: runner), background: target.background)
                if let notes {
                    controller.showNotes(notes)
                } else if target.commit != nil || target.uncommitted {
                    controller.navigate(to: target)
                }
            } catch {
                showFailure("Heres can't open “\(target.folder.lastPathComponent)”.", error)
            }
        }
    }

    private func show(_ client: GitClient, background: Bool) -> RepoWindowController {
        let key = RepoKey(root: client.repo.root)
        let controller: RepoWindowController
        if let existing = windows[key] {
            controller = existing
            if !background { controller.showWindow(nil) }
        } else {
            controller = RepoWindowController(client: client, selections: selections) { [weak self] key in self?.windows[key] = nil }
            windows[key] = controller
            controller.open(background: background)
        }
        if !background { NSApp.activate() }
        NSDocumentController.shared.noteNewRecentDocumentURL(URL(fileURLWithPath: client.repo.root, isDirectory: true))
        return controller
    }

    private func showFailure(_ title: String, _ error: GitError) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        if case .failure(_, let message) = BridgeReply(error) { alert.informativeText = message }
        NSApp.activate()
        alert.runModal()
    }
}
