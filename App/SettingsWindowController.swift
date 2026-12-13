import AppKit
import SwiftUI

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
        // 复用窗口不会再触发 onAppear，打开时需同步系统登录项。
        loginItem.refresh()
        if !hasShown {
            window.layoutIfNeeded()
            window.center()
            hasShown = true
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
