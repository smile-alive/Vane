import AppKit
import VaneCore

// 使用 AppKit 生命周期而非 SwiftUI App。SwiftUI 只能在视图内部打开 Settings 场景，
// 而从 Finder 重新打开 Vane 时必须由 AppDelegate 打开设置，因为菜单栏图标隐藏后这是唯一入口。
@main
@MainActor
enum VaneMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication 弱引用其 delegate，run() 直到应用退出才会返回。
        withExtendedLifetime(delegate) { app.run() }
    }
}
