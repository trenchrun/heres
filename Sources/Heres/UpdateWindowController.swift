import AppKit

/// What the update window shows: a check under way, its outcome, or a newer release.
enum UpdateState: Sendable, Equatable {
    case checking, upToDate, available(Release), failed(String)
}

/// Owns the update window, which shows a check's progress and outcome and offers a newer release.
@MainActor
final class UpdateWindowController: NSWindowController, NSWindowDelegate {
    private static let brewCommand = "brew upgrade heres"

    private let updates: UpdateChecker
    private let onClose: () -> Void
    private let message = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let releaseNotes = NSButton(title: "Release Notes", target: nil, action: nil)
    private let spinner = NSProgressIndicator()
    private let buttons = NSStackView()
    private var state: UpdateState?

    /// `onClose` runs whenever the window closes, a check's Cancel included.
    init(updates: UpdateChecker, onClose: @escaping () -> Void) {
        self.updates = updates
        self.onClose = onClose
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 140), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Software Update"
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        super.init(window: window)
        shouldCascadeWindows = false
        window.delegate = self
        window.contentView = content()
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("UpdateWindowController is created in code")
    }

    var isVisible: Bool { window?.isVisible ?? false }

    /// Shows `state` and brings the window forward; an automatic check shows only a newer release.
    func show(_ state: UpdateState, automatic: Bool) {
        if automatic {
            guard case .available = state else { return }
        }
        display(state)
        showWindow(nil)
    }

    /// Fills the window's text and buttons for `state` without showing it.
    func display(_ state: UpdateState) {
        self.state = state
        let current = updates.current
        detail.stringValue = ""
        releaseNotes.isHidden = true
        spinner.isHidden = true
        spinner.stopAnimation(nil)
        buttons.views.forEach(buttons.removeView)
        switch state {
        case .checking:
            message.stringValue = "Checking for updates…"
            spinner.isHidden = false
            spinner.startAnimation(nil)
            addButton("Cancel", #selector(closeWindow(_:)), key: "\u{1b}")
        case .upToDate:
            message.stringValue = "Heres \(current) is the latest version."
            addButton("OK", #selector(closeWindow(_:)), key: "\r")
        case .available(let release):
            message.stringValue = "Heres \(release.version) is available. You have \(current)."
            detail.stringValue = updates.eligibility.reason ?? ""
            releaseNotes.isHidden = false
            switch updates.eligibility {
            case .canInstall:
                addButton("Skip This Version", #selector(skipVersion(_:)))
                addButton("Later", #selector(closeWindow(_:)), key: "\u{1b}")
                addButton("Download…", #selector(download(_:)), key: "\r")
            case .homebrew:
                addButton("Copy Command", #selector(copyCommand(_:)))
                addButton("OK", #selector(closeWindow(_:)), key: "\r")
            case .unsigned, .location, .notWritable:
                addButton("OK", #selector(closeWindow(_:)), key: "\u{1b}")
                addButton("Download…", #selector(download(_:)), key: "\r")
            }
        case .failed(let reason):
            message.stringValue = "Heres couldn't check for updates."
            detail.stringValue = reason
            addButton("OK", #selector(closeWindow(_:)), key: "\r")
        }
        detail.isHidden = detail.stringValue.isEmpty
    }

    func windowWillClose(_ notification: Notification) {
        state = nil
        spinner.stopAnimation(nil)
        onClose()
    }

    private func content() -> NSView {
        let icon = NSImageView(image: NSApp.applicationIconImage)
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.widthAnchor.constraint(equalToConstant: 64).isActive = true
        icon.heightAnchor.constraint(equalToConstant: 64).isActive = true
        message.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        releaseNotes.isBordered = false
        releaseNotes.contentTintColor = .linkColor
        releaseNotes.target = self
        releaseNotes.action = #selector(openReleaseNotes(_:))
        spinner.style = .spinning
        spinner.controlSize = .small
        let text = NSStackView(views: [message, detail, releaseNotes, spinner])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 8
        let top = NSStackView(views: [icon, text])
        top.alignment = .top
        top.spacing = 16
        buttons.spacing = 12
        let column = NSStackView(views: [top, buttons])
        column.orientation = .vertical
        column.alignment = .trailing
        column.spacing = 20
        column.translatesAutoresizingMaskIntoConstraints = false
        for label in [message, detail] { label.preferredMaxLayoutWidth = 340 }
        let view = NSView()
        view.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 20),
            column.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -20),
            column.topAnchor.constraint(equalTo: view.topAnchor, constant: 20), column.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
            text.widthAnchor.constraint(equalToConstant: 340),
        ])
        return view
    }

    private func addButton(_ title: String, _ action: Selector, key: String = "") {
        let button = NSButton(title: title, target: self, action: action)
        button.keyEquivalent = key
        buttons.addView(button, in: .trailing)
    }

    private var release: Release? {
        guard case .available(let release) = state else { return nil }
        return release
    }

    @objc private func closeWindow(_ sender: Any?) {
        close()
    }

    @objc private func download(_ sender: Any?) {
        if let release { NSWorkspace.shared.open(release.diskImage) }
        close()
    }

    @objc private func skipVersion(_ sender: Any?) {
        if let release { updates.skip(release.version) }
        close()
    }

    @objc private func copyCommand(_ sender: Any?) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.brewCommand, forType: .string)
    }

    @objc private func openReleaseNotes(_ sender: Any?) {
        if let release { NSWorkspace.shared.open(release.page) }
    }
}
