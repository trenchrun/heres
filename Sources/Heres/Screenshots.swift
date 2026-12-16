import AppKit
import GitCore
import WebKit

/// The area a screenshot shows around its target, and the PNG's size.
enum ScreenshotCrop {
    /// The CSS px added around the target on each side.
    static let margin = 100.0

    /// The crop around a target in a view's visible area, both in CSS px; nil when the target is outside it.
    static func rectangle(target: CGRect, visible: CGRect) -> CGRect? {
        let shown = target.intersection(visible)
        guard !shown.isNull, shown.width > 0, shown.height > 0 else { return nil }
        return target.insetBy(dx: -margin, dy: -margin).intersection(visible)
    }

    /// The PNG's pixel size for a crop in CSS px: one pixel per CSS px, scaled down to fit the cap.
    static func pixelSize(of crop: CGSize) -> CGSize {
        let width = Double(AgentCosts.screenshotWidth), height = Double(AgentCosts.screenshotHeight)
        let scale = min(1, width / crop.width, height / crop.height)
        return CGSize(
            width: min(width, max(1, (crop.width * scale).rounded())), height: min(height, max(1, (crop.height * scale).rounded()))
        )
    }
}

/// The screenshot paths a window wrote, which are the only ones it deletes.
struct ScreenshotLedger {
    private var paths: [String] = []

    mutating func record(_ path: String) {
        if !paths.contains(path) { paths.append(path) }
    }

    /// The given paths this ledger holds, which it forgets.
    mutating func take(_ requested: [String]) -> [String] {
        let taken = paths.filter(requested.contains)
        paths.removeAll(where: taken.contains)
        return taken
    }

    /// The requested paths this ledger holds, in the requested order, without forgetting them.
    func held(_ requested: [String]) -> [String] {
        requested.filter(paths.contains)
    }

    /// Every path it holds, which it forgets.
    mutating func takeAll() -> [String] {
        defer { paths = [] }
        return paths
    }
}

/// A screenshot that couldn't be taken or written, with the message the page shows.
struct ScreenshotFailure: Error {
    let message: String
}

/// Takes, writes and deletes screenshots in Heres' screenshots folder.
enum Screenshots {
    /// `screenshots/` beside the state file.
    static func folder(besides stateFile: URL) -> URL {
        stateFile.deletingLastPathComponent().appendingPathComponent("screenshots", isDirectory: true)
    }

    /// A web view's visible area in CSS px: its bounds divided by its page zoom.
    @MainActor static func visibleArea(of webView: WKWebView) -> CGRect {
        CGRect(x: 0, y: 0, width: webView.bounds.width / webView.pageZoom, height: webView.bounds.height / webView.pageZoom)
    }

    /// Takes a crop of a web view, given in CSS px, once the view has drawn its latest updates.
    @MainActor static func snapshot(of webView: WKWebView, crop: CGRect) async throws(ScreenshotFailure) -> NSImage {
        let zoom = webView.pageZoom
        let y = webView.isFlipped ? crop.minY * zoom : webView.bounds.height - crop.maxY * zoom
        let configuration = WKSnapshotConfiguration()
        configuration.rect = CGRect(x: crop.minX * zoom, y: y, width: crop.width * zoom, height: crop.height * zoom)
        configuration.afterScreenUpdates = true
        do {
            return try await webView.takeSnapshot(configuration: configuration)
        } catch {
            throw ScreenshotFailure(message: "The snapshot failed: \(error.localizedDescription)")
        }
    }

    /// Writes an image as `<UUID>.png` in `folder`, creating it, drawn at the pixel size.
    static func write(_ image: NSImage, pixelSize: CGSize, in folder: URL) throws(ScreenshotFailure) -> URL {
        let width = Int(pixelSize.width), height = Int(pixelSize.height)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let context = NSGraphicsContext(bitmapImageRep: rep) else {
            throw ScreenshotFailure(message: "The screenshot couldn't be drawn.")
        }
        rep.size = NSSize(width: width, height: height)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: width, height: height), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = rep.representation(using: .png, properties: [:]) else { throw ScreenshotFailure(message: "The screenshot couldn't be encoded.") }
        let url = folder.appendingPathComponent("\(UUID().uuidString).png", isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: url, options: .withoutOverwriting)
        } catch {
            throw ScreenshotFailure(message: "The screenshot couldn't be saved: \(error.localizedDescription)")
        }
        return url
    }

    /// Replaces the pasteboard's contents with the files' URLs, one item each, in order.
    @MainActor static func copy(_ paths: [String], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0, isDirectory: false) as NSURL })
    }

    /// Deletes the files at the paths, logging a delete that fails; a missing file is fine.
    static func delete(_ paths: [String]) {
        for path in paths {
            do {
                try FileManager.default.removeItem(atPath: path)
            } catch let error as CocoaError where error.code == .fileNoSuchFile {
                continue
            } catch {
                NSLog("Heres couldn't delete %@: %@", path, error.localizedDescription)
            }
        }
    }

    /// Removes the folder and the screenshots in it; a missing folder is fine.
    static func removeFolder(_ folder: URL) throws {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch let error as CocoaError where error.code == .fileNoSuchFile {
            return
        }
    }
}
