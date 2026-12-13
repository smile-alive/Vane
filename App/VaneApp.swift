import AppKit
import VaneCore

@main
@MainActor
enum VaneMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication 只弱引用 delegate。
        withExtendedLifetime(delegate) { app.run() }
    }
}
