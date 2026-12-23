import CoreGraphics
import Foundation
import GitCore
import ImageIO
import UniformTypeIdentifiers

extension CLI {
    /// The JPEG of a comment's screenshot, or its picture, within `AgentCosts.mcpScreenshotBytes`; reads only a `<UUID>.png` in the screenshots folder.
    static func screenshotJPEG(
        review id: UUID, comment number: Int, picture: Bool = false, stateFile: URL, isAppRunning: Bool
    ) throws(CLIError) -> Data {
        guard isAppRunning else { throw CLIError("Heres isn't running.") }
        let snapshot = try readSnapshot(fileURL: stateFile)
        guard let review = snapshot.windows.lazy.compactMap(\.review).first(where: { $0.id == id }) else {
            throw CLIError("No review \(id.uuidString) is open in Heres.")
        }
        guard let comment = review.comments.first(where: { $0.number == number }) else {
            throw CLIError("Comment \(number) isn't in review \(id.uuidString).")
        }
        let kind = picture ? "picture" : "screenshot", named = "Comment \(number)'s \(kind)"
        guard let path = picture ? comment.picture?.path : comment.screenshot else { throw CLIError("Comment \(number) has no \(kind).") }
        let folder = stateFile.deletingLastPathComponent().appendingPathComponent("screenshots", isDirectory: true)
        let png = try readImage(path, kind: kind, named: named, folder: folder)
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw CLIError("\(named) can't be read as an image.")
        }
        // its own width, then 75% and 50%, the height in proportion
        for scale in [1.0, 0.75, 0.5] {
            guard let jpeg = jpeg(image, scale: scale) else { throw CLIError("\(named) couldn't be encoded as a JPEG.") }
            if jpeg.count <= AgentCosts.mcpScreenshotBytes { return jpeg }
        }
        let limit = AgentCosts.mcpScreenshotBytes.formatted(.number.locale(Locale(identifier: "en_US")))
        throw CLIError("\(named) doesn't fit in \(limit) bytes, even at half its width.")
    }

    // a file named <UUID>.png directly in the folder, opened without following a link at the folder or the file
    private static func readImage(_ path: String, kind: String, named: String, folder: URL) throws(CLIError) -> Data {
        let outside = CLIError("\(named) isn't in Heres' screenshots folder, so it isn't read.")
        let name = (path as NSString).lastPathComponent
        guard name.hasSuffix(".png"), UUID(uuidString: String(name.dropLast(4))) != nil, path == folder.appendingPathComponent(name).path else {
            throw outside
        }
        var folderStatus = stat()
        if lstat(folder.path, &folderStatus) == 0, folderStatus.st_mode & S_IFMT == S_IFLNK { throw outside }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            let code = errno
            if code == ELOOP { throw outside }
            if code == ENOENT { throw CLIError("\(named) is gone: Heres deletes \(kind)s when their review or window closes.") }
            throw CLIError("\(named) can't be read: \(String(cString: strerror(code)))")
        }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var status = stat()
        guard fstat(descriptor, &status) == 0, status.st_mode & S_IFMT == S_IFREG else { throw outside }
        do {
            return try file.readToEnd() ?? Data()
        } catch {
            throw CLIError("\(named) can't be read: \(error.localizedDescription)")
        }
    }

    // drawn on white at the scaled size, since a JPEG has no transparency
    private static func jpeg(_ image: CGImage, scale: Double) -> Data? {
        let width = max(1, Int((Double(image.width) * scale).rounded())), height = max(1, Int((Double(image.height) * scale).rounded()))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let rectangle = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(rectangle)
        context.interpolationQuality = .high
        context.draw(image, in: rectangle)
        guard let drawn = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, drawn, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }
}
