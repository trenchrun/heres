import AppKit
import Quartz

/// A version the window shows: its label, its copy and its size in bytes.
struct QuickLookPane {
    let label: String, copy: URL, size: Int
}

/// A window with a file's versions side by side in macOS's Quick Look views.
@MainActor
final class QuickLookWindowController: NSWindowController, NSWindowDelegate {
    private static let sizeUnits = ["KB", "MB"]
    // where the next window opens, so that several files' windows don't cover each other
    private static var nextTopLeft = NSPoint.zero

    private let onClose: ([URL]) -> Void
    private var panes: [QuickLookPane] = []
    private var previews: [QLPreviewView] = []

    /// `onClose` runs once the window has closed, with the copies it showed.
    init(name: String, panes: [QuickLookPane], onClose: @escaping ([URL]) -> Void) {
        self.onClose = onClose
        let window = QuickLookWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1_000, height: 700),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = name
        window.contentMinSize = NSSize(width: 480, height: 320)
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        show(panes)
        window.center()
        Self.nextTopLeft = window.cascadeTopLeft(from: Self.nextTopLeft)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("QuickLookWindowController is created in code")
    }

    /// Shows other versions of the file in place of these, and returns the copies it stops showing.
    func replace(_ panes: [QuickLookPane]) -> [URL] {
        let copies = closePreviews()
        show(panes)
        return copies
    }

    func windowWillClose(_ notification: Notification) {
        onClose(closePreviews())
    }

    // a closed preview shows nothing again and has let go of its copy
    private func closePreviews() -> [URL] {
        for preview in previews { preview.close() }
        defer { (previews, panes) = ([], []) }
        return panes.map(\.copy)
    }

    private func show(_ panes: [QuickLookPane]) {
        guard let window else { return }
        self.panes = panes
        let split = NSSplitView()
        split.isVertical = true
        split.dividerStyle = .thin
        for pane in panes { split.addArrangedSubview(paneView(pane)) }
        window.contentView = split
        guard panes.count == 2 else { return }
        window.layoutIfNeeded()
        split.setPosition((split.bounds.width - split.dividerThickness) / 2, ofDividerAt: 0)
    }

    private func paneView(_ pane: QuickLookPane) -> NSView {
        let label = NSTextField(labelWithString: pane.label)
        label.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        let size = NSTextField(labelWithString: Self.text(ofSize: pane.size))
        size.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        size.textColor = .secondaryLabelColor
        let caption = NSStackView(views: [label, size])
        caption.edgeInsets = NSEdgeInsets(top: 6, left: 12, bottom: 6, right: 12)
        let view = NSStackView(views: [caption])
        view.orientation = .vertical
        view.alignment = .leading
        view.spacing = 0
        view.distribution = .fill
        let preview = QLPreviewView()
        // video and sound wait for Play, and the window closes its previews itself, before their copies are deleted
        preview.autostarts = false
        preview.shouldCloseWithWindow = false
        preview.previewItem = pane.copy as NSURL
        previews.append(preview)
        view.addArrangedSubview(preview)
        NSLayoutConstraint.activate([
            preview.widthAnchor.constraint(equalTo: view.widthAnchor), view.widthAnchor.constraint(greaterThanOrEqualToConstant: 160),
        ])
        return view
    }

    // as the page's `formatSize` writes the same file's size
    private static func text(ofSize bytes: Int) -> String {
        guard bytes >= 1_024 else { return "\(bytes) B" }
        let unit = bytes >= 1_024 << 10 ? 1 : 0
        return String(format: "%.1f %@", Double(bytes) / Double(1_024 << (10 * unit)), sizeUnits[unit])
    }
}

// Esc closes the window even while a preview has the keyboard
private final class QuickLookWindow: NSWindow {
    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, event.charactersIgnoringModifiers == "\u{1b}" else {
            super.sendEvent(event)
            return
        }
        performClose(nil)
    }
}
