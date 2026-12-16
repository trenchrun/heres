import AppKit
import Foundation
import GitCore
import Testing
@testable import Heres

private let repository = RepoKey(root: "/repos/one/.git")

private final class Calls {
    var count = 0
}

private struct Folder {
    let root: URL
    var file: URL { root.appendingPathComponent("modes.json", isDirectory: false) }

    init(_ contents: String? = nil) throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("heres-mode-store-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        if let contents { try Data(contents.utf8).write(to: file) }
    }

    @MainActor func store(_ calls: Calls? = nil) -> ModeStore {
        let store = ModeStore(fileURL: file)
        if let calls { store.onChange = { calls.count += 1 } }
        return store
    }

    func remove() {
        try? FileManager.default.removeItem(at: root)
    }
}

@MainActor private func menu(_ entries: [Selector?]) -> NSMenu {
    let menu = NSMenu()
    for action in entries {
        menu.addItem(action.map { NSMenuItem(title: NSStringFromSelector($0), action: $0, keyEquivalent: "") } ?? MainMenu.toolSeparator())
    }
    return menu
}

@MainActor private func shown(_ menu: NSMenu) -> [String] {
    menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "-" : $0.title }
}

@Suite @MainActor struct ModeStoreTests {
    @Test func launchAsksForAModeWithoutAFile() throws {
        let folder = try Folder()
        defer { folder.remove() }

        #expect(folder.store().needsModeChoice)
    }

    @Test func launchDoesntAskOnceADefaultIsChosen() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "product"}"#)
        defer { folder.remove() }

        #expect(!folder.store().needsModeChoice)
    }

    @Test func launchDoesntAskWhenTheFileCantBeRead() throws {
        let folder = try Folder("not json")
        defer { folder.remove() }

        #expect(!folder.store().needsModeChoice)
    }

    @Test func eachWriteRunsOnChange() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let calls = Calls()
        let store = folder.store(calls)

        try store.setRepositoryMode(.product, forRepository: repository)
        try store.setTool("switch", on: true, forRepository: repository)
        try store.setTool("switch", on: false, forRepository: repository)
        _ = store.reply(to: .setDefaultMode(.product))
        _ = store.reply(to: .setTools(mode: .engineering, changes: ["fetch": .bool(false)]))
        _ = store.reply(to: .resetTools(.engineering))
        _ = store.reply(to: .resetModes)

        #expect(calls.count == 7)
    }

    @Test func aFailedWriteDoesntRunOnChange() throws {
        let folder = try Folder(#"{"version": 2}"#)
        defer { folder.remove() }
        let calls = Calls()
        let store = folder.store(calls)

        #expect(throws: GitError.self) { try store.setRepositoryMode(.product, forRepository: repository) }
        _ = store.reply(to: .setDefaultMode(.product))

        #expect(calls.count == 0)
    }

    @Test func readingDoesntRunOnChange() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let calls = Calls()

        _ = folder.store(calls).reply(to: .modes)

        #expect(calls.count == 0)
    }

    @Test func anUnreadableFileGivesEngineeringsDefaults() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": 3}"#)
        defer { folder.remove() }

        let store = folder.store()

        #expect(store.mode(ofRepository: repository) == (.engineering, false))
        #expect(store.tools(forRepository: repository) == ToolCatalog.defaults(.engineering))
    }

    @Test func theDefaultToolsAreEngineeringsWhileNoModeIsChosen() throws {
        let folder = try Folder()
        defer { folder.remove() }

        #expect(folder.store().defaultTools == ToolCatalog.defaults(.engineering))
    }

    @Test func theDefaultToolsAreTheDefaultModesWithItsChanges() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "product", "tools": {"product": {"switch": true}}}"#)
        defer { folder.remove() }
        var expected = ToolCatalog.defaults(.product)
        expected.on.insert("switch")

        #expect(folder.store().defaultTools == expected)
    }

    @Test func anUnreadableFilesFailureNamesTheKeyAndTheFile() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": 3}"#)
        defer { folder.remove() }

        #expect(folder.store().failure == "Invalid defaultMode in \(folder.file.path): expected engineering or product.")
    }

    @Test func anUnreadableFilesWindowReplyCarriesTheFailure() throws {
        let folder = try Folder("not json")
        defer { folder.remove() }

        let reply = folder.store().windowReply(forRepository: repository)

        #expect(reply["mode"] == .string("engineering"))
        #expect(reply["error"] == .string("Invalid \(folder.file.path): expected a JSON object."))
    }

    @Test func resetModesRecoversFromAnUnreadableFile() throws {
        let folder = try Folder("not json")
        defer { folder.remove() }
        let store = folder.store()

        _ = store.reply(to: .resetModes)

        #expect(store.failure == nil)
        #expect(store.needsModeChoice)
    }

    @Test func aRepositorysModeIsItsOwnElseTheDefault() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "product"}"#)
        defer { folder.remove() }
        let store = folder.store()

        try store.setRepositoryMode(.engineering, forRepository: repository)

        #expect(store.mode(ofRepository: repository) == (.engineering, true))
        #expect(store.mode(ofRepository: RepoKey(root: "/repos/two/.git")) == (.product, false))
    }

    @Test func choosingTheDefaultsModeRemovesTheRepositorysOwn() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "product"}"#)
        defer { folder.remove() }
        let store = folder.store()
        try store.setRepositoryMode(.engineering, forRepository: repository)

        try store.setRepositoryMode(.product, forRepository: repository)

        #expect(store.mode(ofRepository: repository) == (.product, false))
    }

    @Test func setToolOnWritesToTheRepositorysCurrentMode() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let store = folder.store()
        try store.setRepositoryMode(.product, forRepository: repository)

        try store.setTool("switch", on: true, forRepository: repository)

        let stored = try ModeSettings.read(from: folder.file)
        #expect(stored.resolved(.product).on.contains("switch"))
        #expect(!stored.isCustomized(.engineering))
    }

    @Test func setToolOffWritesToTheRepositorysCurrentMode() throws {
        let folder = try Folder()
        defer { folder.remove() }
        let store = folder.store()
        try store.setRepositoryMode(.product, forRepository: repository)

        try store.setTool("notes", on: false, forRepository: repository)

        let stored = try ModeSettings.read(from: folder.file)
        #expect(!stored.resolved(.product).on.contains("notes"))
        #expect(!stored.isCustomized(.engineering))
    }

    @Test func aSwitchSetBackToItsDefaultLeavesNoKey() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "engineering"}"#)
        defer { folder.remove() }
        let store = folder.store()

        try store.setTool("renderedMarkdown", on: true, forRepository: repository)
        try store.setTool("renderedMarkdown", on: false, forRepository: repository)

        let stored = try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: folder.file))
        #expect(stored == ["version": .number(1), "defaultMode": .string("engineering")])
    }

    @Test func aTurnedOnToolIsActiveInTheRepositorysTools() throws {
        let folder = try Folder(#"{"version": 1, "defaultMode": "product"}"#)
        defer { folder.remove() }
        let store = folder.store()

        try store.setTool("ranges", on: true, forRepository: repository)

        #expect(store.tools(forRepository: repository).isActive("ranges"))
    }

    @Test func eachToolsMenuItemsBelongToIt() {
        let items: [(Selector, Set<String>)] = [
            (#selector(RepoWindowController.sendSelection(_:)), ["selection"]), (#selector(RepoWindowController.addComment(_:)), ["reviews"]),
            (#selector(RepoWindowController.sendReview(_:)), ["reviews"]), (#selector(RepoWindowController.focusSearch(_:)), ["laneGraph"]),
            (#selector(RepoWindowController.copyMessage(_:)), ["reviews"]),
            (#selector(RepoWindowController.toggleDiffLayout(_:)), ["lineDiff", "whatChanged"]),
            (#selector(RepoWindowController.toggleUncommitted(_:)), ["uncommitted"]),
            (#selector(RepoWindowController.toggleWebsite(_:)), ["sitePreview"]),
            (#selector(RepoWindowController.previousNote(_:)), ["notes"]), (#selector(RepoWindowController.nextNote(_:)), ["notes"]),
            (#selector(RepoWindowController.previousComment(_:)), ["reviews"]), (#selector(RepoWindowController.nextComment(_:)), ["reviews"]),
            (#selector(RepoWindowController.fetchRemotes(_:)), ["fetch"]), (#selector(RepoWindowController.pullBranch(_:)), ["pull"]),
            (#selector(RepoWindowController.getLatest(_:)), ["getLatest"]), (#selector(RepoWindowController.switchBranch(_:)), ["switch"]),
            (#selector(RepoWindowController.newBranch(_:)), ["newBranch"]), (#selector(RepoWindowController.cleanUp(_:)), ["cleanUp"]),
        ]

        #expect(items.map { MainMenu.tools(for: $0.0) } == items.map(\.1))
    }

    @Test func refreshBelongsToNoTool() {
        #expect(MainMenu.tools(for: #selector(RepoWindowController.refreshRepo(_:))) == nil)
    }

    @Test(arguments: ["lineDiff", "whatChanged"])
    func toggleSideBySideShowsWithEitherChangesTool(changes: String) {
        let view = menu([#selector(RepoWindowController.toggleDiffLayout(_:))])
        var tools = ToolCatalog.defaults(.engineering)
        tools.choices[.changes] = changes

        MainMenu.showItems(of: tools, in: view)

        #expect(shown(view) == ["toggleDiffLayout:"])
    }

    @Test func anOffToolsItemsAreHidden() {
        let repository = menu([
            #selector(RepoWindowController.fetchRemotes(_:)), #selector(RepoWindowController.pullBranch(_:)),
            #selector(RepoWindowController.switchBranch(_:)), #selector(RepoWindowController.newBranch(_:)), #selector(RepoWindowController.cleanUp(_:)),
        ])

        var tools = ToolCatalog.defaults(.product)
        tools.on.insert("fetch")

        MainMenu.showItems(of: tools, in: repository)

        #expect(shown(repository) == ["fetchRemotes:"])
    }

    @Test(arguments: [false, true])
    func aHistorysWindowSwapsKeepVersionsForStartTrackingAndStop(history: Bool) {
        let repository = menu([
            #selector(RepoWindowController.refreshRepo(_:)), nil, #selector(RepoWindowController.toggleKeptVersions(_:)),
            #selector(RepoWindowController.startTrackingFolder(_:)), #selector(RepoWindowController.stopKeepingFolder(_:)),
        ])

        MainMenu.showItems(of: ToolCatalog.defaults(.product), in: repository, history: history)

        #expect(shown(repository) == (history
            ? ["refreshRepo:", "-", "startTrackingFolder:", "stopKeepingFolder:"] : ["refreshRepo:", "-", "toggleKeptVersions:"]))
    }

    @Test func aHistorysWindowHidesTheItemsOfToolsItsPageHides() {
        let repository = menu([
            #selector(RepoWindowController.focusSearch(_:)), #selector(RepoWindowController.fetchRemotes(_:)),
            #selector(RepoWindowController.pullBranch(_:)), #selector(RepoWindowController.getLatest(_:)),
            #selector(RepoWindowController.switchBranch(_:)), #selector(RepoWindowController.newBranch(_:)),
            #selector(RepoWindowController.cleanUp(_:)), #selector(RepoWindowController.addComment(_:)),
        ])
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.formUnion(["laneGraph", "fetch", "pull", "getLatest", "switch", "newBranch", "cleanUp", "reviews"])

        MainMenu.showItems(of: tools, in: repository, history: true)

        #expect(shown(repository) == ["addComment:"])
    }

    @Test func noWindowShowsNeitherHistoryItem() {
        let repository = menu([#selector(RepoWindowController.startTrackingFolder(_:)), #selector(RepoWindowController.stopKeepingFolder(_:))])

        MainMenu.showItems(of: nil, in: repository)

        #expect(shown(repository) == [])
    }

    @Test func aSeparatorBetweenHiddenItemsIsHiddenToo() {
        let edit = menu([
            #selector(NSText.copy(_:)), nil, #selector(RepoWindowController.sendSelection(_:)), #selector(RepoWindowController.addComment(_:)), nil,
            #selector(RepoWindowController.focusSearch(_:)),
        ])
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.subtract(["selection", "reviews"])

        MainMenu.showItems(of: tools, in: edit)

        #expect(shown(edit) == ["copy:", "-", "focusSearch:"])
    }

    @Test func aSeparatorAtAMenusEdgeIsHidden() {
        let view = menu([
            #selector(RepoWindowController.previousNote(_:)), nil, #selector(RepoWindowController.refreshRepo(_:)), nil,
            #selector(RepoWindowController.nextComment(_:)),
        ])
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.subtract(["notes", "reviews"])

        MainMenu.showItems(of: tools, in: view)

        #expect(shown(view) == ["refreshRepo:"])
    }

    @Test func anItemTurnedOnAgainShowsWithItsSeparator() {
        let edit = menu([#selector(NSText.copy(_:)), nil, #selector(RepoWindowController.sendSelection(_:))])
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.remove("selection")
        MainMenu.showItems(of: tools, in: edit)

        MainMenu.showItems(of: ToolCatalog.defaults(.engineering), in: edit)

        #expect(shown(edit) == ["copy:", "-", "sendSelection:"])
    }

    @Test func aSeparatorAppKitAddedIsLeftAsItWas() {
        let edit = menu([#selector(NSText.copy(_:)), #selector(RepoWindowController.focusSearch(_:))])
        let added = NSMenuItem.separator()
        added.isHidden = true
        edit.insertItem(added, at: 1)

        MainMenu.showItems(of: ToolCatalog.defaults(.engineering), in: edit)

        #expect(added.isHidden)
    }

    @Test func aSeparatorAppKitAddedEndsTheGroupBeforeIt() {
        let edit = menu([#selector(NSText.copy(_:)), nil, #selector(RepoWindowController.sendSelection(_:))])
        edit.addItem(.separator())
        edit.addItem(withTitle: "Writing Tools", action: nil, keyEquivalent: "")
        var tools = ToolCatalog.defaults(.engineering)
        tools.on.remove("selection")

        MainMenu.showItems(of: tools, in: edit)

        #expect(shown(edit) == ["copy:", "-", "Writing Tools"])
    }
}
