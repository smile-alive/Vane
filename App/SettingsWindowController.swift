import AppKit
import SwiftUI

/// The single-pane Settings window. Titled "Vane Settings" and without minimize or zoom, as the HIG asks of
/// a settings window with one pane.
@MainActor
final class SettingsWindowController {
    private let window: NSWindow
    private let loginItem: LoginItem
    private var hasShown = false

    init(loginItem: LoginItem) {
        self.loginItem = loginItem
        let content = NSHostingController(rootView: SettingsView(loginItem: loginItem))
        content.sizingOptions = .preferredContentSize
        window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable]
        window.title = String(localized: "Vane Settings")
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
    }

    func show() {
        // The window outlives its closing, and onAppear doesn't fire again when it reopens; the user may have
        // changed the login item in System Settings meanwhile.
        loginItem.refresh()
        if !hasShown {
            // Center once the hosting controller has sized the window, so the final height is centered.
            window.layoutIfNeeded()
            window.center()
            hasShown = true
        }
        // A menu bar app is never frontmost on its own; without this the window opens behind others.
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
