import AppKit
import SwiftUI
import VaneCore

/// The menu bar icon and its panel. A click shows the panel, as the HIG asks of menu bar extras; the panel
/// replaces a menu because fan tiles and mode buttons do not fit one.
@MainActor
final class StatusItemController: NSObject, NSWindowDelegate,
    @MainActor NSStatusItemExpandedInterfaceDelegate
{
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = MenuPanel()
    private var outsideClickMonitor: Any?

    init(monitor: ThermalMonitor, modes: FanModeController) {
        super.init()

        let content = NSHostingController(
            rootView: PanelView(monitor: monitor, modes: modes) { [weak self] in
                self?.statusItem.expandedInterfaceSession?.cancel()
            }
            .background(GlassBackground())
            .clipShape(.rect(cornerRadius: MenuPanel.cornerRadius))
        )
        // The default sizing (min/max constraints) sizes the window to the view; .preferredContentSize loops here.
        panel.contentViewController = content
        panel.delegate = self

        // A click on the icon starts an expanded interface session: the system highlights the icon, keeps keyboard
        // focus right and ends the session on a second click; the delegate only shows and hides the panel.
        statusItem.expandedInterfaceDelegate = self

        guard let button = statusItem.button else { return }
        Task { [weak button] in
            for await symbol in Observations({ Self.symbol(for: monitor.snapshot.fans) }) {
                button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Vane")
            }
        }
    }

    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        // Size the window to its content first so positioning uses the final height.
        panel.layoutIfNeeded()
        positionPanel()
        // Key status keeps controls in their active look; a non-key panel draws them dimmed.
        panel.makeKeyAndOrderFront(nil)
        // Vane never becomes the active app, so clicks in other apps reach only a global monitor. The session
        // ends on focus changes the system sees, but a click on the desktop or another app is not guaranteed one.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.statusItem.expandedInterfaceSession?.cancel() }
        }
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        panel.orderOut(nil)
        if let outsideClickMonitor { NSEvent.removeMonitor(outsideClickMonitor) }
        outsideClickMonitor = nil
    }

    /// Distance between the bottom of the menu bar and the top of a native status menu, measured on macOS 27.
    /// Measured from the status bar window, not the button: the button's height varies with its content.
    private static let menuGap: CGFloat = 1

    /// Hangs the panel under the icon like a menu, kept on screen.
    private func positionPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window, let screen = buttonWindow.screen
        else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let visible = screen.visibleFrame
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: buttonWindow.frame.minY - Self.menuGap))
    }

    // The panel resizes with its content (a mode note appears, sensors fail); keep its top under the icon.
    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { positionPanel() }
    }

    private static func symbol(for fans: [Fan]) -> String {
        if fans.isEmpty { return "thermometer.medium" }
        return fans.allSatisfy(\.isSystemControlled) ? "fan" : "fan.fill"
    }
}

/// A borderless panel that floats over the menu bar without activating Vane, like a status menu.
private final class MenuPanel: NSPanel {
    static let cornerRadius: CGFloat = 16

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }
}

/// Liquid Glass behind the panel, so it reads like the system menus.
private struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = MenuPanel.cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}
