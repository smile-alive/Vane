import AppKit
import SwiftUI

/// 管理单窗格设置窗口。遵循人机界面指南对单窗格设置窗口的规范，标题为「Vane Settings」并隐藏最小化与缩放按钮。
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
        // 窗口关闭后不释放，重新打开时不触发 onAppear。在此刷新，同步用户在系统设置中对登录项的更改。
        loginItem.refresh()
        if !hasShown {
            // 等 hosting controller 确定窗口尺寸后再居中，按最终高度居中显示。
            window.layoutIfNeeded()
            window.center()
            hasShown = true
        }
        // 菜单栏应用不会自动置于前台，不激活会导致窗口在其他窗口后面打开。
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }
}
