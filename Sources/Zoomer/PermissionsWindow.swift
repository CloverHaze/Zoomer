import AppKit
import ApplicationServices

@MainActor
final class PermissionsWindow: NSWindowController {
    private let accessibilityStatus = NSTextField(labelWithString: "")
    private let inputStatus = NSTextField(labelWithString: "")
    private var timer: Timer?

    static var needsSetup: Bool { !AXIsProcessTrusted() || !CGPreflightListenEventAccess() }

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 510, height: 275),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "Zoomer Permissions"
        window.isReleasedWhenClosed = false
        super.init(window: window)

        let heading = NSTextField(labelWithString: "Allow Zoomer to manage windows")
        heading.font = .systemFont(ofSize: 20, weight: .semibold)
        let accessibility = permissionRow("Accessibility", detail: "Move and resize windows in other apps.",
                                          status: accessibilityStatus, action: #selector(requestAccessibility))
        let input = permissionRow("Input Monitoring", detail: "Detect global shortcuts and mouse gestures.",
                                  status: inputStatus, action: #selector(requestInputMonitoring))
        let done = NSButton(title: "Done", target: self, action: #selector(closePanel))
        done.keyEquivalent = "\r"
        let footer = NSStackView(views: [NSView(), done])

        let stack = NSStackView(views: [heading, accessibility, input, footer])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 20
        stack.translatesAutoresizingMaskIntoConstraints = false
        guard let content = window.contentView else { return }
        content.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 25),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -24),
            accessibility.widthAnchor.constraint(equalTo: stack.widthAnchor),
            input.widthAnchor.constraint(equalTo: stack.widthAnchor),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor)
        ])
        window.center()
    }

    required init?(coder: NSCoder) { nil }

    override func showWindow(_ sender: Any?) {
        refreshStatus()
        if timer == nil {
            timer = Timer.scheduledTimer(timeInterval: 0.5, target: self,
                                         selector: #selector(updateWhileVisible),
                                         userInfo: nil, repeats: true)
        }
        if #available(macOS 14, *) {
            NSApp.activate()
        } else {
            NSApp.activate(ignoringOtherApps: true)
        }
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(sender)
    }

    private func permissionRow(_ title: String, detail: String, status: NSTextField,
                               action: Selector) -> NSStackView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 13, weight: .semibold)
        let description = NSTextField(labelWithString: detail)
        description.textColor = .secondaryLabelColor
        let labels = NSStackView(views: [label, description, status])
        labels.orientation = .vertical
        labels.alignment = .leading
        labels.spacing = 3
        let button = NSButton(title: "Open System Settings", target: self, action: action)
        button.setAccessibilityLabel("Open " + title + " in System Settings")
        let row = NSStackView(views: [labels, NSView(), button])
        row.alignment = .centerY
        return row
    }

    @objc private func updateWhileVisible() {
        guard window?.isVisible == true else {
            timer?.invalidate()
            timer = nil
            return
        }
        refreshStatus()
    }

    private func refreshStatus() {
        setStatus(accessibilityStatus, allowed: AXIsProcessTrusted())
        setStatus(inputStatus, allowed: CGPreflightListenEventAccess())
    }

    private func setStatus(_ label: NSTextField, allowed: Bool) {
        label.stringValue = allowed ? "Allowed" : "Permission needed"
        label.textColor = allowed ? .systemGreen : .secondaryLabelColor
    }

    @objc private func requestAccessibility() {
        if !AXIsProcessTrusted() {
            let prompt = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
            AXIsProcessTrustedWithOptions(prompt)
        }
        openPrivacyPane("Privacy_Accessibility")
    }

    @objc private func requestInputMonitoring() {
        if !CGPreflightListenEventAccess() { CGRequestListenEventAccess() }
        openPrivacyPane("Privacy_ListenEvent")
    }

    private func openPrivacyPane(_ pane: String) {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane) {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func closePanel() { close() }
}
