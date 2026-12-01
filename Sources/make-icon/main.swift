import AppKit

let usage = """
    Usage: make-icon <input.svg> <output.icns>
               Renders a square SVG into the ten iconset images and builds an .icns from them with iconutil.
    """

/// A failure of the tool, printed as its message.
struct ToolError: Error, CustomStringConvertible {
    let description: String
}

/// The iconset's file names and pixel sizes, from `icon_16x16.png` to `icon_512x512@2x.png`.
let iconsetImages: [(name: String, pixels: Int)] = [16, 32, 128, 256, 512].flatMap { points in
    [("icon_\(points)x\(points).png", points), ("icon_\(points)x\(points)@2x.png", points * 2)]
}

/// Loads an image file and checks that it is square.
func loadSquareImage(_ file: URL) throws -> NSImage {
    guard FileManager.default.fileExists(atPath: file.path) else { throw ToolError(description: "No file at \(file.path).") }
    guard let image = NSImage(contentsOf: file), image.size.width > 0, image.size.height > 0 else {
        throw ToolError(description: "\(file.path) doesn't load as an image.")
    }
    guard image.size.width == image.size.height else {
        throw ToolError(description: "\(file.path) is \(Int(image.size.width))×\(Int(image.size.height)), not square.")
    }
    return image
}

/// Renders an image into a square sRGB PNG with alpha.
func pngData(of image: NSImage, pixels: Int) throws -> Data {
    guard let context = CGContext(
        data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw ToolError(description: "Can't create a \(pixels)×\(pixels) bitmap.") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
    image.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let cgImage = context.makeImage(), let data = NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) else {
        throw ToolError(description: "Can't encode the \(pixels)×\(pixels) image as PNG.")
    }
    return data
}

/// Writes the iconset images of an image into an `.iconset` folder.
func writeIconset(of image: NSImage, to iconset: URL) throws {
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for (name, pixels) in iconsetImages {
        try pngData(of: image, pixels: pixels).write(to: iconset.appendingPathComponent(name))
    }
}

/// Builds an `.icns` file from an iconset folder with iconutil.
func runIconutil(iconset: URL, output: URL) throws {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconset.path, "-o", output.path]
    let stderr = Pipe()
    process.standardError = stderr
    try process.run()
    let message = String(decoding: stderr.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw ToolError(description: "iconutil failed with status \(process.terminationStatus): \(message.trimmingCharacters(in: .whitespacesAndNewlines))")
    }
}

do {
    let arguments = Array(CommandLine.arguments.dropFirst())
    guard arguments.count == 2 else { throw ToolError(description: usage) }
    let input = URL(fileURLWithPath: arguments[0])
    let output = URL(fileURLWithPath: arguments[1])
    let image = try loadSquareImage(input)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("make-icon-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let iconset = folder.appendingPathComponent("AppIcon.iconset", isDirectory: true)
    try writeIconset(of: image, to: iconset)
    try runIconutil(iconset: iconset, output: output)
    print("Wrote \(output.path)")
} catch {
    FileHandle.standardError.write(Data("make-icon: \(error)\n".utf8))
    exit(1)
}
