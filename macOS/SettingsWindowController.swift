import AppKit
import SwiftUI

final class SettingsWindowController {
    private let window: NSWindow
    private let loginItem: LoginItem
    private var hasShown = false
    private static let frameName = "Settings"

    init(loginItem: LoginItem) {
        self.loginItem = loginItem
        let content = NSHostingController(rootView: SettingsView(loginItem: loginItem))
        content.sizingOptions = .preferredContentSize
        window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable]
        window.title = String(localized: "Vane Settings")
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    }

    func show() {
        // 复用窗口不会再触发 onAppear，打开时需同步系统登录项。
        loginItem.refresh()
        if !hasShown {
            window.layoutIfNeeded()
            if !window.setFrameUsingName(Self.frameName, force: true) { window.center() }
            window.setFrameAutosaveName(Self.frameName)
            hasShown = true
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
