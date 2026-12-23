import CoreGraphics
import Foundation
import GitCore
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import heres_cli

@Suite struct MCPScreenshotTests {
    @Test func aPlainScreenshotIsAJPEGAtFullSizeWithinTheCap() async throws {
        try await withScreenshot(png(noise: 0)) { shot in
            let jpeg = try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)

            #expect(jpeg.prefix(2) == Data([0xFF, 0xD8]))
            #expect(jpeg.count <= AgentCosts.mcpScreenshotBytes)
            #expect(try pixelSize(jpeg) == CGSize(width: 1_200, height: 900))
        }
    }

    @Test func aNoisyScreenshotComesBackSmallerWithinTheCap() async throws {
        try await withScreenshot(png(noise: noisyOpacity)) { shot in
            let jpeg = try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)

            let size = try pixelSize(jpeg)
            #expect(jpeg.prefix(2) == Data([0xFF, 0xD8]))
            #expect(jpeg.count <= AgentCosts.mcpScreenshotBytes)
            #expect(size.width < 1_200 && size.width >= 600)
            #expect(abs(size.height / size.width - 0.75) < 0.01)
        }
    }

    @Test func aScreenshotThatFitsAtNoSizeIsRefused() async throws {
        try await withScreenshot(png(noise: 1)) { shot in
            #expect(throws: CLIError("Comment 1's screenshot doesn't fit in 100,000 bytes, even at half its width.")) {
                try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)
            }
        }
    }

    @Test(arguments: Placement.allCases)
    func aPathOutsideTheScreenshotsFolderOrThroughALinkIsRefusedAndLeftUntouched(placement: Placement) async throws {
        let image = try png(noise: 0)
        try await withStateFolder { state in
            let (path, file) = try placement.place(image, in: state)
            let review = try writeReview(screenshot: path, in: state)

            #expect(throws: CLIError("Comment 1's screenshot isn't in Heres' screenshots folder, so it isn't read.")) {
                try CLI.screenshotJPEG(review: review, comment: 1, stateFile: state.file, isAppRunning: true)
            }
            #expect(try Data(contentsOf: file) == image)
        }
    }

    @Test func aMissingFileIsGone() async throws {
        try await withStateFolder { state in
            let review = try writeReview(screenshot: screenshots(state).appendingPathComponent("\(UUID().uuidString).png").path, in: state)

            #expect(throws: CLIError("Comment 1's screenshot is gone: Heres deletes screenshots when their review or window closes.")) {
                try CLI.screenshotJPEG(review: review, comment: 1, stateFile: state.file, isAppRunning: true)
            }
        }
    }

    @Test func aFileThatIsntAnImageIsRefusedAndLeftUntouched() async throws {
        let text = Data("not an image".utf8)
        try await withScreenshot(text) { shot in
            #expect(throws: CLIError("Comment 1's screenshot can't be read as an image.")) {
                try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)
            }
            let after = try Data(contentsOf: shot.file)
            #expect(after == text)
        }
    }

    @Test func heresNotRunningIsAnError() async throws {
        try await withScreenshot(png(noise: 0)) { shot in
            #expect(throws: CLIError("Heres isn't running.")) {
                try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: false)
            }
        }
    }

    @Test func aReviewNoWindowHoldsIsAnError() async throws {
        let id = UUID()
        try await withScreenshot(png(noise: 0)) { shot in
            #expect(throws: CLIError("No review \(id.uuidString) is open in Heres.")) {
                try CLI.screenshotJPEG(review: id, comment: 1, stateFile: shot.state.file, isAppRunning: true)
            }
        }
    }

    @Test func aCommentTheReviewLacksIsAnError() async throws {
        try await withScreenshot(png(noise: 0)) { shot in
            #expect(throws: CLIError("Comment 3 isn't in review \(shot.review.uuidString).")) {
                try CLI.screenshotJPEG(review: shot.review, comment: 3, stateFile: shot.state.file, isAppRunning: true)
            }
        }
    }

    @Test func aCommentWithoutAScreenshotIsAnError() async throws {
        try await withStateFolder { state in
            let review = try writeReview(screenshot: nil, in: state)

            #expect(throws: CLIError("Comment 1 has no screenshot.")) {
                try CLI.screenshotJPEG(review: review, comment: 1, stateFile: state.file, isAppRunning: true)
            }
        }
    }

    @Test func thePictureIsReadWhenAskedForAndTheScreenshotOtherwise() async throws {
        try await withScreenshot(png(noise: 0), picture: png(noise: 0, width: 554, height: 1_200)) { shot in
            let picture = try CLI.screenshotJPEG(review: shot.review, comment: 1, picture: true, stateFile: shot.state.file, isAppRunning: true)
            let screenshot = try CLI.screenshotJPEG(review: shot.review, comment: 1, stateFile: shot.state.file, isAppRunning: true)

            #expect(picture.prefix(2) == Data([0xFF, 0xD8]))
            #expect(picture.count <= AgentCosts.mcpScreenshotBytes)
            #expect(try pixelSize(picture) == CGSize(width: 554, height: 1_200))
            #expect(try pixelSize(screenshot) == CGSize(width: 1_200, height: 900))
        }
    }

    @Test func aCommentWithoutAPictureIsAnError() async throws {
        try await withScreenshot(png(noise: 0)) { shot in
            #expect(throws: CLIError("Comment 1 has no picture.")) {
                try CLI.screenshotJPEG(review: shot.review, comment: 1, picture: true, stateFile: shot.state.file, isAppRunning: true)
            }
        }
    }

    @Test(arguments: Placement.allCases)
    func aPictureOutsideTheScreenshotsFolderOrThroughALinkIsRefusedAndLeftUntouched(placement: Placement) async throws {
        let image = try png(noise: 0)
        try await withStateFolder { state in
            let (path, file) = try placement.place(image, in: state)
            let review = try writeReview(screenshot: nil, picture: path, in: state)

            #expect(throws: CLIError("Comment 1's picture isn't in Heres' screenshots folder, so it isn't read.")) {
                try CLI.screenshotJPEG(review: review, comment: 1, picture: true, stateFile: state.file, isAppRunning: true)
            }
            #expect(try Data(contentsOf: file) == image)
        }
    }

    @Test func aMissingPictureIsGone() async throws {
        try await withStateFolder { state in
            let path = screenshots(state).appendingPathComponent("\(UUID().uuidString).png").path
            let review = try writeReview(screenshot: nil, picture: path, in: state)

            #expect(throws: CLIError("Comment 1's picture is gone: Heres deletes pictures when their review or window closes.")) {
                try CLI.screenshotJPEG(review: review, comment: 1, picture: true, stateFile: state.file, isAppRunning: true)
            }
        }
    }
}

enum Placement: CaseIterable, Sendable {
    case besideTheStateFile, upAndBackDown, linkPointingOut, nameNotAUUID

    func place(_ image: Data, in state: StateFolder) throws -> (path: String, file: URL) {
        let name = "\(UUID().uuidString).png", folder = screenshots(state)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        switch self {
        case .besideTheStateFile:
            let file = state.folder.appendingPathComponent(name)
            try image.write(to: file)
            return (file.path, file)
        case .upAndBackDown:
            let file = folder.appendingPathComponent(name)
            try image.write(to: file)
            return (folder.path + "/../screenshots/" + name, file)
        case .linkPointingOut:
            let outside = state.folder.appendingPathComponent("outside.png"), link = folder.appendingPathComponent(name)
            try image.write(to: outside)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: outside)
            return (link.path, outside)
        case .nameNotAUUID:
            let file = folder.appendingPathComponent("shot.png")
            try image.write(to: file)
            return (file.path, file)
        }
    }
}

struct Screenshot {
    let state: StateFolder
    let review: UUID
    let file: URL
}

func withScreenshot(_ data: Data, picture: Data? = nil, _ body: (Screenshot) async throws -> Void) async throws {
    try await withStateFolder { state in
        let folder = screenshots(state), file = folder.appendingPathComponent("\(UUID().uuidString).png")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: file)
        let added = try picture.map { data in
            let file = folder.appendingPathComponent("\(UUID().uuidString).png")
            try data.write(to: file)
            return file.path
        }
        let review = try writeReview(screenshot: file.path, picture: added, in: state)
        try await body(Screenshot(state: state, review: review, file: file))
    }
}

func png(noise: Double, width: Int = 1_200, height: Int = 900) throws -> Data {
    let rectangle = CGRect(x: 0, y: 0, width: width, height: height)
    let space = CGColorSpaceCreateDeviceRGB(), info = CGImageAlphaInfo.noneSkipLast.rawValue
    let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info))
    context.setFillColor(CGColor(red: 0.5, green: 0.5, blue: 0.5, alpha: 1))
    context.fill(rectangle)
    if noise > 0 {
        var words = [UInt64](repeating: 0, count: width * height / 2), state: UInt64 = 0x9E37_79B9_7F4A_7C15
        words.withUnsafeMutableBufferPointer { buffer in
            for index in buffer.indices {
                state ^= state >> 12
                state ^= state << 25
                state ^= state >> 27
                buffer[index] = state &* 2_685_821_657_736_338_717
            }
        }
        let provider = try #require(CGDataProvider(data: words.withUnsafeBytes { Data($0) } as CFData))
        let layer = try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGBitmapInfo(rawValue: info), provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent))
        context.setAlpha(noise)
        context.draw(layer, in: rectangle)
    }
    let image = try #require(context.makeImage())
    let data = NSMutableData()
    let destination = try #require(CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination))
    return data as Data
}

func pixelSize(_ image: Data) throws -> CGSize {
    let source = try #require(CGImageSourceCreateWithData(image as CFData, nil))
    let decoded = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    return CGSize(width: decoded.width, height: decoded.height)
}

private let noisyOpacity = 0.19

private func screenshots(_ state: StateFolder) -> URL {
    state.folder.appendingPathComponent("screenshots", isDirectory: true)
}

private func writeReview(screenshot: String?, picture: String? = nil, in state: StateFolder) throws -> UUID {
    let anchor = try NoteAnchor(commit: nil, uncommitted: true, base: nil, file: RepoPath("index.html"), lines: nil)
    let comment = try ReviewComment(
        number: 1, anchor: anchor, diffLines: [], text: "Make this bigger.", reply: nil, screenshot: screenshot,
        picture: picture.map { path in try ReviewPicture(path: path, rect: nil) })
    let review = try Review(id: UUID(), comments: [comment], sent: SentReview(id: UUID(), at: Date(timeIntervalSince1970: 1_796_133_802), comments: [1]))
    try state.write([WindowSelection(repo: "/tmp/one", commonDir: "/tmp/one/.git", report: .empty, review: review)])
    return review.id
}
