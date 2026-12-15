import AppKit
import Foundation
import Testing
@testable import Heres

private let visible = CGRect(x: 0, y: 0, width: 900, height: 700)

private func withFolder(_ body: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("heres-screenshots-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try body(directory)
}

@Suite struct ScreenshotsTests {
    @Suite struct Crop {
        @Test func theCropAdds100CSSPixelsOnEachSide() {
            #expect(ScreenshotCrop.rectangle(target: CGRect(x: 200, y: 300, width: 300, height: 60), visible: visible)
                == CGRect(x: 100, y: 200, width: 500, height: 260))
        }

        @Test(arguments: [
            (CGRect(x: 40, y: 300, width: 100, height: 60), CGRect(x: 0, y: 200, width: 240, height: 260)),
            (CGRect(x: 300, y: 20, width: 100, height: 60), CGRect(x: 200, y: 0, width: 300, height: 180)),
            (CGRect(x: 760, y: 300, width: 100, height: 60), CGRect(x: 660, y: 200, width: 240, height: 260)),
            (CGRect(x: 300, y: 650, width: 100, height: 60), CGRect(x: 200, y: 550, width: 300, height: 150)),
            (CGRect(x: -50, y: -50, width: 1_000, height: 800), visible),
        ])
        func theCropIsClampedToTheVisibleArea(target: CGRect, crop: CGRect) {
            #expect(ScreenshotCrop.rectangle(target: target, visible: visible) == crop)
        }

        @Test(arguments: [
            CGRect(x: 0, y: 700, width: 100, height: 60), CGRect(x: 0, y: -60, width: 100, height: 60),
            CGRect(x: 950, y: 10, width: 100, height: 60), CGRect(x: -100, y: 10, width: 100, height: 60),
        ])
        func aTargetOutsideTheVisibleAreaHasNoCrop(target: CGRect) {
            #expect(ScreenshotCrop.rectangle(target: target, visible: visible) == nil)
        }

        @Test(arguments: [
            (CGSize(width: 640, height: 480), CGSize(width: 640, height: 480)),
            (CGSize(width: 250.4, height: 100.6), CGSize(width: 250, height: 101)),
            (CGSize(width: 1_200, height: 900), CGSize(width: 1_200, height: 900)),
            (CGSize(width: 2_400, height: 600), CGSize(width: 1_200, height: 300)),
            (CGSize(width: 600, height: 1_800), CGSize(width: 300, height: 900)),
            (CGSize(width: 3_000, height: 1_800), CGSize(width: 1_200, height: 720)),
        ])
        func thePixelSizeIsOnePixelPerCSSPixelScaledDownToFitTheCap(crop: CGSize, pixels: CGSize) {
            #expect(ScreenshotCrop.pixelSize(of: crop) == pixels)
        }
    }

    @Suite struct Ledger {
        @Test func takeGivesOnlyThePathsItRecordedAndForgetsThem() {
            var ledger = ScreenshotLedger()
            ledger.record("/s/a.png")
            ledger.record("/s/b.png")

            #expect(ledger.take(["/s/b.png", "/s/c.png", "/etc/hosts"]) == ["/s/b.png"])
            #expect(ledger.take(["/s/b.png"]) == [])
        }

        @Test func heldGivesThePathsItHoldsInTheRequestedOrderAndForgetsNone() {
            var ledger = ScreenshotLedger()
            ledger.record("/s/a.png")
            ledger.record("/s/b.png")

            #expect(ledger.held(["/s/b.png", "/s/c.png", "/s/a.png"]) == ["/s/b.png", "/s/a.png"])
            #expect(ledger.take(["/s/a.png", "/s/b.png"]) == ["/s/a.png", "/s/b.png"])
        }

        @Test func takeAllGivesEveryPathOnceAndForgetsThem() {
            var ledger = ScreenshotLedger()
            ledger.record("/s/a.png")
            ledger.record("/s/b.png")
            _ = ledger.take(["/s/a.png"])
            ledger.record("/s/c.png")

            #expect(ledger.takeAll() == ["/s/b.png", "/s/c.png"])
            #expect(ledger.takeAll() == [])
        }
    }

    @Suite struct Files {
        @Test func theFolderIsScreenshotsBesideTheStateFile() {
            let folder = Screenshots.folder(besides: URL(fileURLWithPath: "/support/Heres/selection.json"))

            #expect(folder.path == "/support/Heres/screenshots")
        }

        @Test @MainActor func anImageIsWrittenAsAPNGOfThePixelSizeInANewFolder() throws {
            try withFolder { folder in
                let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
                    NSColor.systemBlue.setFill()
                    rect.fill()
                    return true
                }

                let url = try Screenshots.write(image, pixelSize: CGSize(width: 150, height: 100), in: folder)

                let rep = try #require(NSBitmapImageRep(data: try Data(contentsOf: url)))
                #expect(url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL)
                #expect(url.pathExtension == "png")
                #expect(UUID(uuidString: url.deletingPathExtension().lastPathComponent) != nil)
                #expect([rep.pixelsWide, rep.pixelsHigh] == [150, 100] as [Int])
            }
        }

        @Test func deleteRemovesTheFilesAndSkipsMissingOnes() throws {
            try withFolder { folder in
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("a.png")
                try Data([1]).write(to: file)

                Screenshots.delete([folder.appendingPathComponent("missing.png").path, file.path])

                #expect(!FileManager.default.fileExists(atPath: file.path))
            }
        }

        @Test @MainActor func copyPutsOneFileURLItemPerPathOnThePasteboardInOrder() {
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("heres-test-\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            pasteboard.setString("before", forType: .string)

            Screenshots.copy(["/s/b.png", "/s/a.png"], to: pasteboard)

            #expect((pasteboard.pasteboardItems ?? []).map { $0.string(forType: .fileURL) } == ["file:///s/b.png", "file:///s/a.png"])
        }

        @Test func removeFolderRemovesItAndAMissingFolderIsFine() throws {
            try withFolder { folder in
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try Data([1]).write(to: folder.appendingPathComponent("a.png"))

                try Screenshots.removeFolder(folder)
                try Screenshots.removeFolder(folder)

                #expect(!FileManager.default.fileExists(atPath: folder.path))
            }
        }
    }
}
