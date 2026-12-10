import AppKit
import VaneCore

// AppKit lifecycle rather than a SwiftUI App: SwiftUI opens its Settings scene only from inside a view, and
// reopening Vane from Finder (the only way in when the menu bar icon is hidden) has to open it from here.
@main
@MainActor
enum VaneMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        // NSApplication holds its delegate weakly; run() returns only at quit.
        withExtendedLifetime(delegate) { app.run() }
    }
}
