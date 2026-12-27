import Foundation
import ImageIO
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// A file's picture as a PNG, or why there is none.
public enum FilePicture: Sendable, Equatable {
    case drawn(png: Data, width: Int, height: Int), noPicture, tookTooLong
}

/// Draws files' pictures with QuickLookThumbnailing.
public enum FilePictures {
    /// The box in pixels a picture fits in.
    public static let side = 1_600

    /// Draws macOS's thumbnail of a file, never its icon, within `side` × `side` pixels, giving up after `timeout`.
    public static func draw(_ file: URL, side: Int = side, timeout: Duration = .seconds(20)) async -> FilePicture {
        await Drawing(file: file, side: side).picture(timeout: timeout)
    }
}

// one thumbnail request, which its actor starts, cancels and answers
private actor Drawing {
    private let request: QLThumbnailGenerator.Request
    private var waiting: CheckedContinuation<FilePicture, Never>?

    init(file: URL, side: Int) {
        request = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: side, height: side), scale: 1, representationTypes: .thumbnail)
    }

    func picture(timeout: Duration) async -> FilePicture {
        let timer = Task {
            try await Task.sleep(for: timeout)
            giveUp()
        }
        defer { timer.cancel() }
        return await withCheckedContinuation { continuation in
            waiting = continuation
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { thumbnail, error in
                let picture = Self.picture(thumbnail, error)
                Task { await self.finish(picture) }
            }
        }
    }

    private func giveUp() {
        QLThumbnailGenerator.shared.cancel(request)
        finish(.tookTooLong)
    }

    // the first answer counts: the generator also answers a request that was cancelled
    private func finish(_ picture: FilePicture) {
        waiting?.resume(returning: picture)
        waiting = nil
    }

    private static func picture(_ thumbnail: QLThumbnailRepresentation?, _ error: (any Error)?) -> FilePicture {
        if let error = error as? QLThumbnailError, error.code == .requestCancelled { return .tookTooLong }
        guard let image = thumbnail?.cgImage else { return .noPicture }
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            preconditionFailure("ImageIO writes PNGs")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return .noPicture }
        return .drawn(png: png as Data, width: image.width, height: image.height)
    }
}
