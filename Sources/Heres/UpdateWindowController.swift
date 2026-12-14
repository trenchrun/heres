import AppKit

/// What the update window shows: a check under way, its outcome, a newer release, or its install.
enum UpdateState: Sendable, Equatable {
    case checking, upToDate, available(Release), failed(String)
    case downloading(Release, Double), verifying(Release), installFailed(Release, String)
}

/// What Install and Relaunch needs from the app: the installer, the unsent comments' question, and the quit that relaunches.
@MainActor struct UpdateInstall {
    let installer: UpdateInstaller
    let confirm: () -> Bool
    let relaunch: () -> Void
}

/// Owns the update window, which shows a check's progress and outcome, offers a newer release and installs it.
@MainActor
final class UpdateWindowController: NSWindowController, NSWindowDelegate {
    private static let brewCommand = "brew upgrade heres"

    private let updates: UpdateChecker
    private let install: UpdateInstall?
    private let onClose: () -> Void
    private let message = NSTextField(wrappingLabelWithString: "")
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let releaseNotes = NSButton(title: "Release Notes", target: nil, action: nil)
    private let spinner = NSProgressIndicator()
    private let progressBar = NSProgressIndicator()
    private let buttons = NSStackView()
    private var state: UpdateState?
    private var installTask: Task<Void, Never>?

    /// `install` is nil when Heres can't update itself; `onClose` runs whenever the window closes, a check's Cancel included.
    init(updates: UpdateChecker, install: UpdateInstall?, onClose: @escaping () -> Void) {
        self.updates = updates
        self.install = install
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

    /// Shows `state` and brings the window forward; an automatic check shows only a newer release, and an install keeps its own state.
    func show(_ state: UpdateState, automatic: Bool) {
        if automatic {
            guard case .available = state else { return }
        }
        if installTask == nil { display(state) }
        showWindow(nil)
    }

    /// Fills the window's text and buttons for `state` without showing it.
    func display(_ state: UpdateState) {
        if case .downloading = self.state, case .downloading(_, let fraction) = state {
            self.state = state
            progressBar.doubleValue = fraction
            return
        }
        self.state = state
        let current = updates.current
        detail.stringValue = ""
        releaseNotes.isHidden = true
        spinner.isHidden = true
        spinner.stopAnimation(nil)
        progressBar.isHidden = true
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
            switch (updates.eligibility, install) {
            case (.canInstall, .some):
                addButton("Skip This Version", #selector(skipVersion(_:)))
                addButton("Later", #selector(closeWindow(_:)), key: "\u{1b}")
                addButton("Install and Relaunch", #selector(installUpdate(_:)), key: "\r")
            case (.homebrew, _):
                addButton("Copy Command", #selector(copyCommand(_:)))
                addButton("OK", #selector(closeWindow(_:)), key: "\r")
            default:
                addButton("OK", #selector(closeWindow(_:)), key: "\u{1b}")
                addButton("Download…", #selector(download(_:)), key: "\r")
            }
        case .failed(let reason):
            message.stringValue = "Heres couldn't check for updates."
            detail.stringValue = reason
            addButton("OK", #selector(closeWindow(_:)), key: "\r")
        case .downloading(let release, let fraction):
            message.stringValue = "Downloading Heres \(release.version)…"
            progressBar.isHidden = false
            progressBar.doubleValue = fraction
            addButton("Cancel", #selector(cancelInstall(_:)), key: "\u{1b}")
        case .verifying:
            message.stringValue = "Checking the download…"
            spinner.isHidden = false
            spinner.startAnimation(nil)
        case .installFailed(_, let reason):
            message.stringValue = "Heres couldn't install the update."
            detail.stringValue = reason
            addButton("OK", #selector(closeWindow(_:)), key: "\u{1b}")
            addButton("Download…", #selector(download(_:)), key: "\r")
        }
        detail.isHidden = detail.stringValue.isEmpty
    }

    func windowWillClose(_ notification: Notification) {
        installTask?.cancel()
        installTask = nil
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
        progressBar.style = .bar
        progressBar.isIndeterminate = false
        progressBar.minValue = 0
        progressBar.maxValue = 1
        let text = NSStackView(views: [message, detail, releaseNotes, spinner, progressBar])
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
            text.widthAnchor.constraint(equalToConstant: 340), progressBar.widthAnchor.constraint(equalTo: text.widthAnchor),
        ])
        return view
    }

    private func addButton(_ title: String, _ action: Selector, key: String = "") {
        let button = NSButton(title: title, target: self, action: action)
        button.keyEquivalent = key
        buttons.addView(button, in: .trailing)
    }

    private var release: Release? {
        switch state {
        case .available(let release), .downloading(let release, _), .verifying(let release), .installFailed(let release, _): release
        case .checking, .upToDate, .failed, nil: nil
        }
    }

    @objc private func closeWindow(_ sender: Any?) {
        close()
    }

    @objc private func download(_ sender: Any?) {
        if let release { NSWorkspace.shared.open(release.diskImage) }
        close()
    }

    @objc private func installUpdate(_ sender: Any?) {
        guard let install, let release, installTask == nil else { return }
        display(.downloading(release, 0))
        installTask = Task { [weak self] in await self?.runInstall(release, install) }
    }

    // a cancelled install discards what it prepared and leaves the window to Cancel or closing
    private func runInstall(_ release: Release, _ install: UpdateInstall) async {
        let prepared: PreparedUpdate
        do throws(UpdateError) {
            prepared = try await install.installer.prepare(release) { [weak self] fraction in
                guard !Task.isCancelled else { return }
                // the download's end is reported as 1, after which checking it takes no measurable progress
                self?.display(fraction < 1 ? .downloading(release, fraction) : .verifying(release))
            }
        } catch {
            guard !Task.isCancelled else { return }
            installTask = nil
            display(.installFailed(release, error.message))
            return
        }
        guard !Task.isCancelled else {
            install.installer.discard(prepared)
            return
        }
        installTask = nil
        guard install.confirm() else {
            install.installer.discard(prepared)
            display(.available(release))
            return
        }
        do throws(UpdateError) {
            try install.installer.install(prepared)
        } catch {
            display(.installFailed(release, error.message))
            return
        }
        install.relaunch()
    }

    @objc private func cancelInstall(_ sender: Any?) {
        installTask?.cancel()
        installTask = nil
        if let release { display(.available(release)) }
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
