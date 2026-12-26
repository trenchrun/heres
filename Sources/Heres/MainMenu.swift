import AppKit
import GitCore

/// Builds the app's main menu; repo commands reach the key window's controller through the responder chain.
@MainActor
enum MainMenu {
    private static let recentFolders = RecentFolders()
    private static let aboutAction = AboutAction()
    private static let toolItems = ToolItems()
    private static let toolSeparatorID = NSUserInterfaceItemIdentifier("toolSeparator")
    private static let repositoryMenuID = NSUserInterfaceItemIdentifier("repositoryMenu")
    private static let titles: [Selector: AppText] = [
        #selector(RepoWindowController.fetchRemotes(_:)): .fetch, #selector(RepoWindowController.pullBranch(_:)): .pull,
        #selector(RepoWindowController.getLatest(_:)): .getLatest,
        #selector(RepoWindowController.switchBranch(_:)): .switchBranch, #selector(RepoWindowController.newBranch(_:)): .newBranch,
        #selector(RepoWindowController.toggleDiffLayout(_:)): .toggleDiffLayout, #selector(RepoWindowController.toggleUncommitted(_:)): .toggleUncommitted,
        #selector(RepoWindowController.toggleKeptVersions(_:)): .keepVersionsItem,
    ]
    private static let itemTools: [Selector: Set<String>] = [
        #selector(RepoWindowController.sendSelection(_:)): ["selection"], #selector(RepoWindowController.addComment(_:)): ["reviews"],
        #selector(RepoWindowController.sendReview(_:)): ["reviews"], #selector(RepoWindowController.focusSearch(_:)): ["laneGraph"],
        #selector(RepoWindowController.copyMessage(_:)): ["reviews"],
        #selector(RepoWindowController.toggleDiffLayout(_:)): ["lineDiff", "whatChanged"],
        #selector(RepoWindowController.toggleUncommitted(_:)): ["uncommitted"],
        #selector(RepoWindowController.toggleWebsite(_:)): ["sitePreview"],
        #selector(RepoWindowController.previousNote(_:)): ["notes"], #selector(RepoWindowController.nextNote(_:)): ["notes"],
        #selector(RepoWindowController.previousComment(_:)): ["reviews"], #selector(RepoWindowController.nextComment(_:)): ["reviews"],
        #selector(RepoWindowController.fetchRemotes(_:)): ["fetch"], #selector(RepoWindowController.pullBranch(_:)): ["pull"],
        #selector(RepoWindowController.getLatest(_:)): ["getLatest"], #selector(RepoWindowController.switchBranch(_:)): ["switch"],
        #selector(RepoWindowController.newBranch(_:)): ["newBranch"], #selector(RepoWindowController.cleanUp(_:)): ["cleanUp"],
        #selector(RepoWindowController.toggleKeptVersions(_:)): ["keptVersions"],
    ]
    // the tools a folder's history hides, as `FOLDER_HIDDEN` in web/js/tools.js
    private static let folderHiddenTools: Set<String> = [
        "laneGraph", "fetch", "pull", "getLatest", "switch", "newBranch", "cleanUp", "worktrees", "drafts", "onlineDrafts", "draftStatus", "ranges",
    ]
    private static let historyItems: Set<Selector> = [
        #selector(RepoWindowController.startTrackingFolder(_:)), #selector(RepoWindowController.stopKeepingFolder(_:)),
    ]

    /// The modes' names in the app.
    static func name(of mode: Mode) -> String {
        switch mode {
        case .engineering: "Engineering"
        case .product: "Product"
        }
    }

    static func make() -> NSMenu {
        let mainMenu = NSMenu()
        mainMenu.addItem(submenu(appMenu()))
        mainMenu.addItem(submenu(fileMenu()))
        mainMenu.addItem(submenu(editMenu()))
        mainMenu.addItem(submenu(viewMenu()))
        let repository = submenu(repositoryMenu())
        repository.identifier = repositoryMenuID
        mainMenu.addItem(repository)
        let windowMenu = windowMenu()
        mainMenu.addItem(submenu(windowMenu))
        NSApp.windowsMenu = windowMenu
        return mainMenu
    }

    /// The key equivalent and modifiers of the main menu's item whose action is `action`, or nil when it has none.
    static func keyEquivalent(of action: Selector) -> (key: String, modifiers: NSEvent.ModifierFlags)? {
        guard let item = NSApp.mainMenu.flatMap({ item(with: action, in: $0) }), !item.keyEquivalent.isEmpty else { return nil }
        return (item.keyEquivalent, item.keyEquivalentModifierMask)
    }

    /// The tools any of which shows a menu item, or nil for an item every mode keeps.
    static func tools(for action: Selector) -> Set<String>? {
        itemTools[action]
    }

    /// A separator that `showItems` hides when it would be doubled or at the menu's edge.
    static func toolSeparator() -> NSMenuItem {
        let item = NSMenuItem.separator()
        item.identifier = toolSeparatorID
        return item
    }

    /// Hides the menu's items none of whose tools is active or that don't fit the window's kind, and tool separators left doubled or at an edge.
    static func showItems(of tools: ResolvedTools?, in menu: NSMenu, history: Bool = false) {
        var separator: NSMenuItem?
        var afterItem = false
        for item in menu.items {
            if item.isSeparatorItem {
                if item.identifier == toolSeparatorID {
                    item.isHidden = true
                    if afterItem { separator = item }
                } else if !item.isHidden {
                    // a separator AppKit added, such as the Edit menu's before Writing Tools, stays as AppKit set it
                    separator = nil
                }
                afterItem = false
                continue
            }
            // a folder's history shows its own items in place of Keep Versions of This Folder; nil tools show every other item
            if let action = item.action, historyItems.contains(action) {
                item.isHidden = !history
            } else if history, item.action == #selector(RepoWindowController.toggleKeptVersions(_:)) {
                item.isHidden = true
            } else if let action = item.action, let owners = itemTools[action] {
                item.isHidden = (history && owners.isSubset(of: folderHiddenTools))
                    || (tools.map { tools in !owners.contains(where: tools.isActive) } ?? false)
            }
            guard !item.isHidden else { continue }
            separator?.isHidden = false
            separator = nil
            afterItem = true
        }
    }

    /// Shows the main menu's items of the tools active in the main window's repository, titled in its words.
    static func updateToolItems() {
        let tools = (NSApp.mainWindow?.windowController as? RepoWindowController)?.tools
        for item in NSApp.mainMenu?.items ?? [] {
            guard let menu = item.submenu else { continue }
            if item.identifier == repositoryMenuID {
                item.title = AppWords.text(.repositoryMenu, tools)
                menu.title = item.title
            }
            for entry in menu.items {
                if let action = entry.action, let text = titles[action] { entry.title = AppWords.text(text, tools) }
            }
            if menu.delegate === toolItems { toolItems.menuNeedsUpdate(menu) }
        }
    }

    private static func item(with action: Selector, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.action == action { return item }
            if let submenu = item.submenu, let found = self.item(with: action, in: submenu) { return found }
        }
        return nil
    }

    private static func appMenu() -> NSMenu {
        let menu = NSMenu(title: "Heres")
        menu.addItem(withTitle: "About Heres", action: #selector(AboutAction.showAboutPanel(_:)), keyEquivalent: "").target = aboutAction
        menu.addItem(withTitle: "Check for Updates…", action: #selector(AppDelegate.checkForUpdates(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(AppDelegate.showSettings(_:)), keyEquivalent: ",")
        menu.addItem(withTitle: "Setup Assistant…", action: #selector(AppDelegate.showSetupAssistant(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Hide Heres", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        menu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
            .keyEquivalentModifierMask = [.command, .option]
        menu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Heres", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    private static func fileMenu() -> NSMenu {
        let menu = NSMenu(title: "File")
        menu.addItem(withTitle: "Open…", action: #selector(AppDelegate.openDocument(_:)), keyEquivalent: "o")
        let recents = NSMenu(title: "Open Recent")
        recents.delegate = recentFolders
        menu.addItem(withTitle: "Open Recent", action: nil, keyEquivalent: "").submenu = recents
        menu.addItem(.separator())
        menu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        return menu
    }

    private static func editMenu() -> NSMenu {
        let menu = NSMenu(title: "Edit")
        menu.delegate = toolItems
        menu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        menu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        menu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        menu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        menu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Send Selection to Agent", action: #selector(RepoWindowController.sendSelection(_:)), keyEquivalent: "\r")
        menu.addItem(withTitle: "Add Comment", action: #selector(RepoWindowController.addComment(_:)), keyEquivalent: "K")
        menu.addItem(withTitle: "Send Review to Agent", action: #selector(RepoWindowController.sendReview(_:)), keyEquivalent: "\r")
            .keyEquivalentModifierMask = [.command, .shift]
        menu.addItem(withTitle: "Copy Review as Message", action: #selector(RepoWindowController.copyMessage(_:)), keyEquivalent: "")
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Find…", action: #selector(RepoWindowController.focusSearch(_:)), keyEquivalent: "f")
        return menu
    }

    private static func viewMenu() -> NSMenu {
        let menu = NSMenu(title: "View")
        menu.delegate = toolItems
        let modes = NSMenu(title: "Mode")
        for mode in Mode.allCases {
            let item = modes.addItem(withTitle: name(of: mode), action: #selector(RepoWindowController.chooseMode(_:)), keyEquivalent: "")
            item.representedObject = mode.rawValue
        }
        menu.addItem(submenu(modes))
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Refresh", action: #selector(RepoWindowController.refreshRepo(_:)), keyEquivalent: "r")
        menu.addItem(withTitle: AppWords.text(.toggleDiffLayout, nil), action: #selector(RepoWindowController.toggleDiffLayout(_:)), keyEquivalent: "d")
        menu.addItem(withTitle: AppWords.text(.toggleUncommitted, nil), action: #selector(RepoWindowController.toggleUncommitted(_:)), keyEquivalent: "u")
        menu.addItem(withTitle: "Toggle Website Preview", action: #selector(RepoWindowController.toggleWebsite(_:)), keyEquivalent: "p")
            .keyEquivalentModifierMask = [.command, .option]
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Previous Note", action: #selector(RepoWindowController.previousNote(_:)), keyEquivalent: "[")
        menu.addItem(withTitle: "Next Note", action: #selector(RepoWindowController.nextNote(_:)), keyEquivalent: "]")
        menu.addItem(withTitle: "Previous Comment", action: #selector(RepoWindowController.previousComment(_:)), keyEquivalent: "[")
            .keyEquivalentModifierMask = [.command, .option]
        menu.addItem(withTitle: "Next Comment", action: #selector(RepoWindowController.nextComment(_:)), keyEquivalent: "]")
            .keyEquivalentModifierMask = [.command, .option]
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: "Enter Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        return menu
    }

    private static func repositoryMenu() -> NSMenu {
        let menu = NSMenu(title: AppWords.text(.repositoryMenu, nil))
        menu.delegate = toolItems
        menu.addItem(withTitle: AppWords.text(.fetch, nil), action: #selector(RepoWindowController.fetchRemotes(_:)), keyEquivalent: "F")
        menu.addItem(withTitle: AppWords.text(.pull, nil), action: #selector(RepoWindowController.pullBranch(_:)), keyEquivalent: "P")
        menu.addItem(withTitle: AppWords.text(.getLatest, nil), action: #selector(RepoWindowController.getLatest(_:)), keyEquivalent: "L")
        menu.addItem(withTitle: AppWords.text(.switchBranch, nil), action: #selector(RepoWindowController.switchBranch(_:)), keyEquivalent: "b")
        menu.addItem(withTitle: AppWords.text(.newBranch, nil), action: #selector(RepoWindowController.newBranch(_:)), keyEquivalent: "N")
        menu.addItem(withTitle: "Clean Up…", action: #selector(RepoWindowController.cleanUp(_:)), keyEquivalent: "")
        menu.addItem(toolSeparator())
        menu.addItem(withTitle: AppWords.text(.keepVersionsItem, nil), action: #selector(RepoWindowController.toggleKeptVersions(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Start Tracking This Folder…", action: #selector(RepoWindowController.startTrackingFolder(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "Stop Keeping Versions…", action: #selector(RepoWindowController.stopKeepingFolder(_:)), keyEquivalent: "")
        return menu
    }

    private static func windowMenu() -> NSMenu {
        let menu = NSMenu(title: "Window")
        menu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Bring All to Front", action: #selector(NSApplication.arrangeInFront(_:)), keyEquivalent: "")
        return menu
    }

    private static func submenu(_ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
        item.submenu = menu
        return item
    }
}

@MainActor
private final class AboutAction: NSObject {
    @objc func showAboutPanel(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [.credits: AboutPanel.credits()])
    }
}

/// Shows a menu's items of the tools active in the main window's repository each time the menu opens, and every item without one.
@MainActor
private final class ToolItems: NSObject, NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let window = NSApp.mainWindow?.windowController as? RepoWindowController
        MainMenu.showItems(of: window?.tools, in: menu, history: window?.isHistory == true)
    }
}

/// Fills Open Recent with NSDocumentController's recent folders, and its Clear Menu item, each time it opens.
@MainActor
private final class RecentFolders: NSObject, NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = NSDocumentController.shared.recentDocumentURLs
        let names = urls.map(\.lastPathComponent)
        for url in urls {
            var title = url.lastPathComponent
            // folders with the same name show their parent folder too
            if names.filter({ $0 == title }).count > 1 {
                title += " — " + (url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath
            }
            let item = menu.addItem(withTitle: title, action: #selector(AppDelegate.openRecent(_:)), keyEquivalent: "")
            item.representedObject = url
            item.toolTip = (url.path as NSString).abbreviatingWithTildeInPath
        }
        if !urls.isEmpty { menu.addItem(.separator()) }
        menu.addItem(withTitle: "Clear Menu", action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: "")
            .target = NSDocumentController.shared
    }
}
