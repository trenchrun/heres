import Foundation
import Testing
import GitCore

private func withModesFile(_ contents: String?, _ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-modes-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appendingPathComponent("modes.json")
    if let contents { try Data(contents.utf8).write(to: url) }
    try body(url)
}

private func stored(_ url: URL) throws -> [String: JSONValue] {
    try JSONDecoder().decode([String: JSONValue].self, from: Data(contentsOf: url))
}

private let dataViews = ["tableView", "spreadsheetView", "settingsView", "notebookView"]
private let documentViews = ["wordView", "pdfView", "slidesView"]
private let softwareViews = ["shownText", "translationsView"]
private let siteViews = ["sitePreview", "sitePictures"]
private let fileViews = ["renderedMarkdown", "readingView", "imageCompare", "svgCompare"] + dataViews + documentViews + softwareViews
    + ["quickLook"] + siteViews
private let switches = fileViews + [
    "uncommitted", "unsaved", "keptVersions", "worktrees", "drafts", "onlineDrafts", "draftStatus", "ranges", "status", "plainStatus", "notes",
    "selection", "reviews", "cloudSend", "screenshots", "taskCommits", "plainReplies", "versionNotes", "fetch", "pull", "getLatest", "switch",
    "newBranch", "cleanUp", "getBack", "saveCopy", "startPreview",
]
private let defaultChoices: [ToolRegion: String] = [.words: "gitTerms", .history: "laneGraph", .details: "commitPane", .changes: "lineDiff"]
private let engineeringOff = Set(fileViews).union([
    "unsaved", "keptVersions", "drafts", "onlineDrafts", "draftStatus", "plainStatus", "getLatest", "taskCommits", "plainReplies", "versionNotes",
    "screenshots", "getBack", "saveCopy", "startPreview",
])
private let engineeringOn = Set(switches).subtracting(engineeringOff)
private let productOff: Set = [
    "quickLook", "uncommitted", "worktrees", "ranges", "status", "selection", "fetch", "pull", "switch", "newBranch", "cleanUp",
]
private let productChoices: [ToolRegion: String] = [.words: "plainWords", .history: "timeline", .details: "timelineCard", .changes: "whatChanged"]
private let bothMessageSentences = "The user asks for replies in plain words, without code, file names or git terms. "
    + "The user asks you to commit the changes."

@Suite struct ToolCatalogTests {
    @Test func theToolsAreTheCatalogsInDisplayOrder() {
        #expect(ToolCatalog.tools.map(\.id) == [
            "gitTerms", "plainWords", "laneGraph", "timeline", "commitPane", "timelineCard", "lineDiff", "whatChanged",
        ] + switches)
        #expect(ToolCatalog.tools.map(\.region) == [
            .words, .words, .history, .history, .details, .details, .changes, .changes,
            .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews, .fileViews,
            .fileViews, .fileViews, .fileViews, .fileViews,
            .workingState, .workingState, .workingState, .workingState, .workingState, .workingState, .workingState, .workingState,
            .agent, .agent, .agent, .agent, .agent, .agent, .agent, .agent, .agent, .agent,
            .actions, .actions, .actions, .actions, .actions, .actions, .actions, .actions, .actions,
        ])
    }

    @Test func idsAreUniqueAcrossRegionsAndTools() {
        let ids = ToolRegion.allCases.map(\.rawValue) + ToolCatalog.tools.map(\.id)

        #expect(Set(ids).count == ids.count)
    }

    @Test func everyRegionHasATool() {
        #expect(Set(ToolCatalog.tools.map(\.region)) == Set(ToolRegion.allCases))
    }

    @Test func theFirstFourRegionsAreChoicesAndTheRestSwitches() {
        #expect(ToolRegion.allCases.map { ToolCatalog.kind(of: $0) } == [.choice, .choice, .choice, .choice, .switches, .switches, .switches, .switches])
    }

    @Test func engineeringHasEverySwitchOnButTheFileViewsUnsavedDraftsPlainStatusGetLatestTaskCommitsAndPlainReplies() {
        #expect(ToolCatalog.defaults(.engineering).on == engineeringOn)
    }

    @Test func productHasItsDefaultSwitches() {
        #expect(ToolCatalog.defaults(.product).on == Set(switches).subtracting(productOff))
    }

    @Test func engineeringChoosesEachRegionsFirstTool() {
        #expect(ToolCatalog.defaults(.engineering).choices == defaultChoices)
    }

    @Test func productChoosesPlainWordsTheTimelineTheTimelineCardAndWhatChanged() {
        #expect(ToolCatalog.defaults(.product).choices == productChoices)
    }

    @Test func cloudSessionsAndScreenshotsFollowReviewsInTheAgentRegionScreenshotsOnInProductOnly() {
        let agent = ToolCatalog.tools.filter { $0.region == .agent }.map(\.id)

        #expect(agent.firstIndex(of: "reviews").map { agent[($0 + 1)...($0 + 2)] } == ["cloudSend", "screenshots"])
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(["cloudSend", "screenshots"]) } == [["cloudSend"], ["cloudSend", "screenshots"]])
    }

    @Test func keptVersionsFollowsUnsavedInTheWorkingStateRegionOnInProductOnly() {
        let workingState = ToolCatalog.tools.filter { $0.region == .workingState }.map(\.id)

        #expect(workingState.firstIndex(of: "keptVersions") == workingState.firstIndex(of: "unsaved").map { $0 + 1 })
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("keptVersions") } == [false, true])
    }

    @Test func onlineDraftsAndDraftStatusFollowDraftsInTheWorkingStateRegionOnInProductOnly() {
        let workingState = ToolCatalog.tools.filter { $0.region == .workingState }.map(\.id)

        #expect(workingState.suffix(4) == ["drafts", "onlineDrafts", "draftStatus", "ranges"])
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(["onlineDrafts", "draftStatus"]) } == [[], ["onlineDrafts", "draftStatus"]])
    }

    @Test func getBackSaveCopyAndStartPreviewFollowCleanUpInTheActionsRegionOnInProductOnly() {
        let actions = ToolCatalog.tools.filter { $0.region == .actions }.map(\.id)

        #expect(actions.suffix(4) == ["cleanUp", "getBack", "saveCopy", "startPreview"])
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(["getBack", "saveCopy", "startPreview"]) }
            == [[], ["getBack", "saveCopy", "startPreview"]])
    }

    @Test func theTableViewsAreOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(["tableView", "spreadsheetView"]) } == [[], ["tableView", "spreadsheetView"]])
    }

    @Test func theSettingsViewIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("settingsView") } == [false, true])
    }

    @Test func theNotebookViewIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("notebookView") } == [false, true])
    }

    @Test func theDocumentViewsFollowTheNotebookViewInTheFileViewsRegion() {
        let views = ToolCatalog.tools.filter { $0.region == .fileViews }.map(\.id)
        let notebook = views.firstIndex(of: "notebookView")!

        #expect(Array(views[(notebook + 1)...]) == documentViews + softwareViews + ["quickLook"] + siteViews)
    }

    @Test func shownTextAndTheTranslationsViewFollowTheSlidesViewOnInProductOnly() {
        let views = ToolCatalog.tools.filter { $0.region == .fileViews }.map(\.id)
        let slides = views.firstIndex(of: "slidesView")!

        #expect(Array(views[(slides + 1)...(slides + 2)]) == softwareViews)
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(softwareViews) } == [[], Set(softwareViews)])
    }

    @Test func quickLookFollowsTheTranslationsViewInTheFileViewsRegionOffInBothModes() {
        let views = ToolCatalog.tools.filter { $0.region == .fileViews }.map(\.id)

        #expect(views.firstIndex(of: "quickLook") == views.firstIndex(of: "translationsView").map { $0 + 1 })
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("quickLook") } == [false, false])
    }

    @Test func versionPicturesFollowTheWebsitePreviewOnInProductOnly() {
        let views = ToolCatalog.tools.filter { $0.region == .fileViews }.map(\.id)

        #expect(views.suffix(2) == ["sitePreview", "sitePictures"])
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("sitePictures") } == [false, true])
    }

    @Test func theWordViewIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("wordView") } == [false, true])
    }

    @Test func theSlidesViewIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("slidesView") } == [false, true])
    }

    @Test func thePDFViewIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("pdfView") } == [false, true])
    }

    @Test func productHoldsEveryFileViewButQuickLookAndEngineeringNone() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.intersection(fileViews) } == [[], Set(fileViews).subtracting(["quickLook"])])
    }

    @Test func versionNotesIsOnInProductOnly() {
        #expect(Mode.allCases.map { ToolCatalog.defaults($0).on.contains("versionNotes") } == [false, true])
    }

    @Test func aScreenshotCostsTheVisualTokensOfTheSizeCap() {
        #expect([AgentCosts.screenshotWidth, AgentCosts.screenshotHeight, AgentCosts.screenshotTokens] == [1_200, 900, 43 * 33] as [Int])
    }

    @Test func aChosenToolAndAnOnSwitchAreActive() {
        let tools = ToolCatalog.defaults(.product)

        #expect([tools.isActive("timeline"), tools.isActive("notes"), tools.isActive("ranges"), tools.isActive("laneGraph")] == [true, true, false, false])
    }

    @Test func validateAcceptsAChoiceAndSwitches() throws {
        try ToolCatalog.validate(["history": .string("laneGraph"), "notes": .bool(false), "fetch": .bool(true)])
    }

    @Test func validateAcceptsEachChoiceRegionsSecondTool() throws {
        try ToolCatalog.validate([
            "history": .string("timeline"), "details": .string("timelineCard"), "words": .string("plainWords"), "changes": .string("whatChanged"),
        ])
    }

    @Test func validateAcceptsTheFileViews() throws {
        try ToolCatalog.validate(["renderedMarkdown": .bool(true), "readingView": .bool(false), "imageCompare": .bool(true), "svgCompare": .bool(true)])
    }

    @Test func validateAcceptsTheDataViews() throws {
        try ToolCatalog.validate(["tableView": .bool(true), "spreadsheetView": .bool(false), "settingsView": .bool(true), "notebookView": .bool(false)])
    }

    @Test func validateAcceptsTheDocumentViews() throws {
        try ToolCatalog.validate(["wordView": .bool(true), "pdfView": .bool(false), "slidesView": .bool(true)])
    }

    @Test func validateAcceptsTheNewSwitches() throws {
        try ToolCatalog.validate([
            "unsaved": .bool(true), "keptVersions": .bool(false), "drafts": .bool(true), "plainStatus": .bool(true), "getLatest": .bool(false),
            "taskCommits": .bool(true), "plainReplies": .bool(false),
        ])
    }

    @Test(arguments: [
        (["timeline": JSONValue.bool(true)], "timeline", "isn't a tool Heres knows"),
        (["agent": .bool(true)], "agent", "isn't a tool Heres knows"),
        (["laneGraph": .bool(true)], "laneGraph", "isn't a tool Heres knows"),
        (["notes": .string("on")], "notes", "expected true or false"),
        (["notes": .null], "notes", "expected true or false"),
        (["history": .string("filmstrip")], "history", "expected laneGraph or timeline"),
        (["history": .bool(true)], "history", "expected laneGraph or timeline"),
        (["details": .string("timeline")], "details", "expected commitPane or timelineCard"),
        (["changes": .string("timeline")], "changes", "expected lineDiff or whatChanged"),
        (["fileViews": .bool(true)], "fileViews", "isn't a tool Heres knows"),
        (["renderedMarkdown": .string("on")], "renderedMarkdown", "expected true or false"),
        (["fetch": .bool(true), "cleanUp": .number(1)], "cleanUp", "expected true or false"),
    ] as [([String: JSONValue], String, String)])
    func validateRefusesNamingTheFirstKeyAtFault(changes: [String: JSONValue], key: String, reason: String) {
        #expect(throws: GitError.invalidRequest(field: key, reason: reason)) { try ToolCatalog.validate(changes) }
    }
}

@Suite struct ModeSettingsTests {
    @Test func theFileIsModesJSONBesideTheStateFile() {
        let url = ModeSettings.fileURL(besides: URL(fileURLWithPath: "/tmp/heres/selection.json"))

        #expect(url == URL(fileURLWithPath: "/tmp/heres/modes.json"))
    }

    @Test func aMissingFileReadsAsNoneChosenAndNothingCustomized() throws {
        try withModesFile(nil) { url in
            let settings = try ModeSettings.read(from: url)

            #expect(settings.defaultMode == nil)
            #expect(settings.mode(ofRepository: "/a/.git") == (.engineering, false))
            #expect(Mode.allCases.map(settings.resolved) == Mode.allCases.map(ToolCatalog.defaults))
            #expect(Mode.allCases.map(settings.isCustomized) == [false, false])
        }
    }

    @Test func aFileWithEachFieldReads() throws {
        let text = #"{"version":1,"defaultMode":"product","repositories":{"/a/.git":"engineering"},"#
            + #""tools":{"product":{"notes":false,"switch":true},"engineering":{"ranges":false,"history":"laneGraph"}}}"#
        try withModesFile(text) { url in
            let settings = try ModeSettings.read(from: url)

            #expect(settings.defaultMode == .product)
            #expect(settings.mode(ofRepository: "/a/.git") == (.engineering, true))
            #expect(settings.mode(ofRepository: "/b/.git") == (.product, false))
            #expect(settings.resolved(.product).on == Set(switches).subtracting(productOff).subtracting(["notes"]).union(["switch"]))
            #expect(settings.resolved(.engineering).on == engineeringOn.subtracting(["ranges"]))
            #expect(settings.resolved(.engineering).choices == defaultChoices)
            #expect(Mode.allCases.map(settings.isCustomized) == [true, true])
        }
    }

    @Test func storedDefaultValuesDontCountAsCustomized() throws {
        try withModesFile(#"{"version":1,"tools":{"product":{"notes":true,"ranges":false,"history":"timeline"}}}"#) { url throws in
            #expect(try ModeSettings.read(from: url).isCustomized(.product) == false)
        }
    }

    @Test func aFileWrittenBeforeProductsTimelineDefaultsResolvesToThemKeepingItsValues() throws {
        try withModesFile(#"{"version":1,"tools":{"product":{"ranges":true,"getLatest":false}}}"#) { url in
            let resolved = try ModeSettings.read(from: url).resolved(.product)

            #expect(resolved.choices == productChoices)
            #expect(resolved.on == Set(switches).subtracting(productOff).union(["ranges"]).subtracting(["getLatest"]))
        }
    }

    @Test func aFileTurningGetBackOffInProductKeepsSaveCopyOn() throws {
        try withModesFile(#"{"version":1,"tools":{"product":{"getBack":false}}}"#) { url in
            let resolved = try ModeSettings.read(from: url).resolved(.product)

            #expect([resolved.isActive("getBack"), resolved.isActive("saveCopy")] == [false, true])
        }
    }

    @Test func aStoredChoiceOfTheTimelineResolvesToTheTimeline() throws {
        try withModesFile(#"{"version":1,"tools":{"engineering":{"history":"timeline"}}}"#) { url in
            let settings = try ModeSettings.read(from: url)

            #expect(settings.resolved(.engineering).choices[.history] == "timeline")
            #expect(settings.resolved(.engineering).isActive("timeline"))
            #expect(settings.isCustomized(.engineering))
        }
    }

    @Test func unknownKeysAndAnUnknownChoiceAreIgnored() throws {
        let text = #"{"version":1,"theme":"dark","tools":{"design":{"x":1},"product":{"history":"filmstrip","pictures":true,"notes":false}}}"#
        try withModesFile(text) { url in
            let settings = try ModeSettings.read(from: url)

            #expect(settings.resolved(.product).choices == productChoices)
            #expect(settings.resolved(.product).on == Set(switches).subtracting(productOff).subtracting(["notes"]))
        }
    }

    @Test func aWriteKeepsUnknownKeysAndAnUnknownChoice() throws {
        let text = #"{"version":1,"theme":"dark","repositories":{"/a/.git":"product"},"#
            + #""tools":{"design":{"x":1},"product":{"history":"filmstrip","pictures":true}}}"#
        try withModesFile(text) { url in
            try ModeSettings.setTools(["notes": .bool(false)], mode: .product, in: url)

            #expect(try stored(url) == [
                "version": .number(1), "theme": .string("dark"), "repositories": .object(["/a/.git": .string("product")]),
                "tools": .object([
                    "design": .object(["x": .number(1)]),
                    "product": .object(["history": .string("filmstrip"), "pictures": .bool(true), "notes": .bool(false)]),
                ]),
            ])
        }
    }

    @Test(arguments: [
        ("not json", nil, "expected a JSON object"),
        (#"{"defaultMode":"product"}"#, "version", "is missing"),
        (#"{"version":2}"#, "version", "2 isn't one this version of Heres reads"),
        (#"{"version":"1"}"#, "version", "expected a whole number"),
        (#"{"version":1,"defaultMode":"design"}"#, "defaultMode", "expected engineering or product"),
        (#"{"version":1,"defaultMode":null}"#, "defaultMode", "expected engineering or product"),
        (#"{"version":1,"repositories":[]}"#, "repositories", "expected an object"),
        (#"{"version":1,"repositories":{"/a/.git":"design"}}"#, "repositories./a/.git", "expected engineering or product"),
        (#"{"version":1,"tools":"none"}"#, "tools", "expected an object"),
        (#"{"version":1,"tools":{"product":[]}}"#, "tools.product", "expected an object"),
        (#"{"version":1,"tools":{"product":{"notes":"off"}}}"#, "tools.product.notes", "expected true or false"),
        (#"{"version":1,"tools":{"engineering":{"history":true}}}"#, "tools.engineering.history", "expected a tool's id"),
    ] as [(String, String?, String)])
    func aWrongTypeIsAnErrorNamingTheKeyAndTheFile(text: String, key: String?, reason: String) throws {
        try withModesFile(text) { url in
            let field = key.map { "\($0) in \(url.path)" } ?? url.path

            #expect(throws: GitError.invalidRequest(field: field, reason: reason)) { try ModeSettings.read(from: url) }
        }
    }

    @Test func setDefaultModeCreatesTheFolderAndWritesTheMode() throws {
        try withModesFile(nil) { url in
            let nested = url.deletingLastPathComponent().appendingPathComponent("missing/modes.json")

            let written = try ModeSettings.setDefaultMode(.product, in: nested)

            #expect(written.defaultMode == .product)
            #expect(try String(contentsOf: nested, encoding: .utf8) == #"{"defaultMode":"product","version":1}"#)
            #expect(try ModeSettings.read(from: nested) == written)
        }
    }

    @Test func setRepositoryModeGivesTheRepositoryItsMode() throws {
        try withModesFile(nil) { url in
            let written = try ModeSettings.setRepositoryMode(.product, commonDir: "/a/.git", in: url)

            #expect(written.mode(ofRepository: "/a/.git") == (.product, true))
            #expect(try stored(url) == ["version": .number(1), "repositories": .object(["/a/.git": .string("product")])])
        }
    }

    @Test func setRepositoryModeAtTheDefaultsModeRemovesTheRepositorysOwn() throws {
        try withModesFile(#"{"version":1,"defaultMode":"product","repositories":{"/a/.git":"engineering","/b/.git":"engineering"}}"#) { url in
            let written = try ModeSettings.setRepositoryMode(.product, commonDir: "/a/.git", in: url)

            #expect(written.mode(ofRepository: "/a/.git") == (.product, false))
            #expect(try stored(url)["repositories"] == .object(["/b/.git": .string("engineering")]))
        }
    }

    @Test func setRepositoryModeRemovesTheEmptiedRepositories() throws {
        try withModesFile(#"{"version":1,"repositories":{"/a/.git":"product"}}"#) { url in
            try ModeSettings.setRepositoryMode(.engineering, commonDir: "/a/.git", in: url)

            #expect(try stored(url) == ["version": .number(1)])
        }
    }

    @Test func aSymlinkedCommonDirReachesTheSameRepository() throws {
        try withModesFile(nil) { url in
            let folder = url.deletingLastPathComponent()
            let repo = folder.appendingPathComponent("repo/.git", isDirectory: true)
            try FileManager.default.createDirectory(at: repo, withIntermediateDirectories: true)
            let link = folder.appendingPathComponent("link")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: repo.deletingLastPathComponent())

            let written = try ModeSettings.setRepositoryMode(.product, commonDir: link.path + "/.git", in: url)
            try ModeSettings.setRepositoryMode(.engineering, commonDir: repo.path + "/", in: url)

            #expect(written.mode(ofRepository: repo.path) == (.product, true))
            #expect(try ModeSettings.read(from: url).mode(ofRepository: link.path + "/.git") == (.engineering, false))
            #expect(try stored(url) == ["version": .number(1)])
        }
    }

    @Test func setToolsWritesOnlyTheValuesThatDifferFromTheDefaults() throws {
        try withModesFile(#"{"version":1}"#) { url in
            let written = try ModeSettings.setTools(
                ["notes": .bool(false), "getLatest": .bool(true), "switch": .bool(true), "history": .string("timeline")], mode: .product, in: url)

            #expect(written.resolved(.product).on == Set(switches).subtracting(productOff).subtracting(["notes"]).union(["switch"]))
            #expect(try stored(url) == ["version": .number(1), "tools": .object(["product": .object(["notes": .bool(false), "switch": .bool(true)])])])
        }
    }

    @Test func setToolsAtADefaultRemovesItsKeyAndTheEmptiedMode() throws {
        try withModesFile(#"{"version":1,"tools":{"product":{"notes":false,"switch":true},"engineering":{"ranges":false}}}"#) { url in
            try ModeSettings.setTools(["notes": .bool(true)], mode: .product, in: url)
            #expect(try stored(url)["tools"] == .object(["product": .object(["switch": .bool(true)]), "engineering": .object(["ranges": .bool(false)])]))

            let written = try ModeSettings.setTools(["switch": .bool(false)], mode: .product, in: url)

            #expect(written.isCustomized(.product) == false)
            #expect(try stored(url)["tools"] == .object(["engineering": .object(["ranges": .bool(false)])]))
        }
    }

    @Test func setToolsRemovesTheEmptiedTools() throws {
        try withModesFile(#"{"version":1,"tools":{"engineering":{"ranges":false}}}"#) { url in
            try ModeSettings.setTools(["ranges": .bool(true)], mode: .engineering, in: url)

            #expect(try stored(url) == ["version": .number(1)])
        }
    }

    @Test func setToolsRefusesAnInvalidChangeWithoutWriting() throws {
        try withModesFile(#"{"version":1}"#) { url throws in
            #expect(throws: GitError.invalidRequest(field: "timeline", reason: "isn't a tool Heres knows")) {
                try ModeSettings.setTools(["timeline": .bool(true)], mode: .product, in: url)
            }
            #expect(try stored(url) == ["version": .number(1)])
        }
    }

    @Test func aWriteToAnUnreadableFileFailsWithoutWriting() throws {
        try withModesFile(#"{"version":1,"tools":"none"}"#) { url throws in
            #expect(throws: GitError.invalidRequest(field: "tools in \(url.path)", reason: "expected an object")) {
                try ModeSettings.setDefaultMode(.product, in: url)
            }
            #expect(try String(contentsOf: url, encoding: .utf8) == #"{"version":1,"tools":"none"}"#)
        }
    }

    @Test func resetToolsRemovesTheModesEntryAndKeepsTheRest() throws {
        let text = #"{"version":1,"defaultMode":"product","repositories":{"/a/.git":"engineering"},"#
            + #""tools":{"product":{"notes":false},"engineering":{"ranges":false}}}"#
        try withModesFile(text) { url in
            let written = try ModeSettings.resetTools(.product, in: url)

            #expect(Mode.allCases.map(written.isCustomized) == [true, false])
            #expect(try stored(url) == [
                "version": .number(1), "defaultMode": .string("product"), "repositories": .object(["/a/.git": .string("engineering")]),
                "tools": .object(["engineering": .object(["ranges": .bool(false)])]),
            ])
        }
    }

    @Test func resetToolsOfTheOnlyCustomizedModeRemovesTheTools() throws {
        try withModesFile(#"{"version":1,"tools":{"product":{"notes":false}}}"#) { url in
            try ModeSettings.resetTools(.product, in: url)

            #expect(try stored(url) == ["version": .number(1)])
        }
    }

    @Test func resetAllWritesOnlyTheVersionOverAnUnreadableFile() throws {
        try withModesFile(#"{"version":1,"tools":"none"}"#) { url in
            let written = try ModeSettings.resetAll(url)

            #expect(written == (try ModeSettings.read(from: url)))
            #expect(written.defaultMode == nil)
            #expect(try String(contentsOf: url, encoding: .utf8) == #"{"version":1}"#)
        }
    }

    @Test func aRepositoryTakesItsOwnModeThenTheDefaultThenEngineering() throws {
        try withModesFile(#"{"version":1,"defaultMode":"product","repositories":{"/a/.git":"engineering"}}"#) { url in
            let settings = try ModeSettings.read(from: url)

            #expect(settings.mode(ofRepository: "/a/.git") == (.engineering, true))
            #expect(settings.mode(ofRepository: "/b/.git") == (.product, false))
        }
        try withModesFile(#"{"version":1}"#) { url throws in
            #expect(try ModeSettings.read(from: url).mode(ofRepository: "/b/.git") == (.engineering, false))
        }
    }

    @Test func aRepositorysToolsAreItsModesWithTheModesCustomizations() throws {
        let text = #"{"version":1,"defaultMode":"product","repositories":{"/a/.git":"engineering"},"tools":{"product":{"plainReplies":false}}}"#
        try withModesFile(text) { url in
            let settings = try ModeSettings.read(from: url)
            let b = settings.tools(ofRepository: "/b/.git")

            #expect(settings.tools(ofRepository: "/a/.git") == ToolCatalog.defaults(.engineering))
            #expect(b.choices == productChoices)
            #expect(b.on == Set(switches).subtracting(productOff).subtracting(["plainReplies"]))
        }
    }

    @Test func theWindowReplyOfARepositoryWithItsOwnMode() throws {
        try withModesFile(#"{"version":1,"repositories":{"/a/.git":"product"},"tools":{"product":{"notes":false}}}"#) { url in
            let reply = try ModeSettings.read(from: url).windowReply(commonDir: "/a/.git")

            #expect(reply == [
                "mode": .string("product"), "own": .bool(true),
                "choices": .object([
                    "words": .string("plainWords"), "history": .string("timeline"), "details": .string("timelineCard"), "changes": .string("whatChanged"),
                ]),
                "on": .array(
                    [
                        "cloudSend", "draftStatus", "drafts", "getBack", "getLatest", "imageCompare", "keptVersions", "notebookView", "onlineDrafts", "pdfView",
                        "plainReplies", "plainStatus", "readingView", "renderedMarkdown", "reviews", "saveCopy", "screenshots", "settingsView",
                        "shownText", "sitePictures", "sitePreview", "slidesView", "spreadsheetView", "startPreview", "svgCompare", "tableView",
                        "taskCommits", "translationsView", "unsaved", "versionNotes", "wordView",
                    ].map(JSONValue.string)
                ),
                "error": .null, "messageInstructions": .string(bothMessageSentences),
            ])
        }
    }

    @Test func theWindowReplyOfARepositoryTakingTheDefault() throws {
        try withModesFile(nil) { url in
            let reply = try ModeSettings.read(from: url).windowReply(commonDir: "/a/.git")

            #expect(reply["mode"] == .string("engineering"))
            #expect(reply["own"] == .bool(false))
            #expect(reply["on"] == .array(engineeringOn.sorted().map(JSONValue.string)))
            #expect(reply["error"] == .null)
            #expect(reply["messageInstructions"] == .null)
        }
    }

    @Test func theWindowReplyCarriesPlainRepliesSentenceAloneWhenOnlyItIsOn() throws {
        try withModesFile(#"{"version":1,"defaultMode":"product","tools":{"product":{"taskCommits":false}}}"#) { url in
            let reply = try ModeSettings.read(from: url).windowReply(commonDir: "/a/.git")

            #expect(reply["messageInstructions"] == .string("The user asks for replies in plain words, without code, file names or git terms."))
        }
    }

    @Test func theFailureReplyHasEngineeringsDefaultsAndTheError() {
        let reply = ModeSettings.windowReply(failure: "modes.json couldn't be read")

        #expect(reply == [
            "mode": .string("engineering"), "own": .bool(false),
            "choices": .object([
                "words": .string("gitTerms"), "history": .string("laneGraph"), "details": .string("commitPane"), "changes": .string("lineDiff"),
            ]),
            "on": .array(engineeringOn.sorted().map(JSONValue.string)), "error": .string("modes.json couldn't be read"),
            "messageInstructions": .null,
        ])
    }

    @Test func theSettingsReplyListsEachModesRegionsAndTools() throws {
        try withModesFile(#"{"version":1,"defaultMode":"product","tools":{"product":{"notes":false}}}"#) { url in
            let reply = try ModeSettings.read(from: url).settingsReply()

            func choice(_ id: String, _ options: [String], _ value: String) -> JSONValue {
                .object([
                    "id": .string(id), "kind": .string("choice"), "value": .string(value), "options": .array(options.map(JSONValue.string)),
                    "customized": .bool(false),
                ])
            }
            func region(_ id: String, _ tools: [(String, Bool, Bool)]) -> JSONValue {
                .object(["id": .string(id), "kind": .string("switches"), "tools": .array(tools.map {
                    .object(["id": .string($0.0), "on": .bool($0.1), "customized": .bool($0.2)])
                })])
            }
            func mode(_ id: String, customized: Bool, choices: [ToolRegion: String], off: Set<String>, changed: Set<String>) -> JSONValue {
                func tools(_ ids: [String]) -> [(String, Bool, Bool)] { ids.map { ($0, !off.contains($0), changed.contains($0)) } }
                return .object(["id": .string(id), "customized": .bool(customized), "regions": .array([
                    choice("words", ["gitTerms", "plainWords"], choices[.words]!), choice("history", ["laneGraph", "timeline"], choices[.history]!),
                    choice("details", ["commitPane", "timelineCard"], choices[.details]!), choice("changes", ["lineDiff", "whatChanged"], choices[.changes]!),
                    region("fileViews", tools(fileViews)),
                    region("workingState", tools(["uncommitted", "unsaved", "keptVersions", "worktrees", "drafts", "onlineDrafts", "draftStatus", "ranges"])),
                    region("agent", tools([
                        "status", "plainStatus", "notes", "selection", "reviews", "cloudSend", "screenshots", "taskCommits", "plainReplies", "versionNotes",
                    ])),
                    region("actions", tools(["fetch", "pull", "getLatest", "switch", "newBranch", "cleanUp", "getBack", "saveCopy", "startPreview"])),
                ])])
            }
            #expect(reply == [
                "defaultMode": .string("product"),
                "modes": .array([
                    mode("engineering", customized: false, choices: defaultChoices, off: engineeringOff, changed: []),
                    mode("product", customized: true, choices: productChoices, off: productOff.union(["notes"]), changed: ["notes"]),
                ]),
                "costs": .object([
                    "charactersPerToken": .number(4), "sessionInstruction": .number(600), "reviewSentence": .number(100), "screenshotTokens": .number(1_419),
                    "versionNotesInstruction": .number(700), "keepNotesTool": .number(2_000),
                ]),
            ])
        }
    }

    @Test func theSettingsReplysDefaultModeIsNullUntilChosen() throws {
        try withModesFile(nil) { url throws in
            #expect(try ModeSettings.read(from: url).settingsReply()["defaultMode"] == .null)
        }
    }
}
