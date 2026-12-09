import AppKit
import ServiceManagement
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

    init(monitor: ThermalMonitor, modes: FanModeController, openSettings: @escaping () -> Void) {
        super.init()

        let content = NSHostingController(
            rootView: PanelContent(monitor: monitor, modes: modes) { [weak self] in
                self?.endSession()
                openSettings()
            }
            .background(GlassBackground())
            .clipShape(.rect(cornerRadius: MenuPanel.cornerRadius))
        )
        // The default sizing (min/max constraints) sizes the window to the view; .preferredContentSize loops here.
        panel.contentViewController = content
        panel.delegate = self
        // Esc closes the panel, as it does a status menu.
        panel.onCancel = { [weak self] in self?.endSession() }

        // A click on the icon starts an expanded interface session: the system highlights the icon, keeps keyboard
        // focus right and ends the session on a second click; the delegate only shows and hides the panel.
        statusItem.expandedInterfaceDelegate = self
        // Assistive technologies press the button rather than click it, and a press never starts a session, so
        // VoiceOver and automation could not open the panel. The action covers that path; clicks still go
        // through the session.
        statusItem.button?.target = self
        statusItem.button?.action = #selector(buttonPressed)

        Task { [weak self] in
            for await waiting in Observations({ modes.isAwaitingApproval }) where waiting {
                self?.endSession()
                Self.askForApproval()
                modes.approvalRequestHandled()
            }
        }

        guard let button = statusItem.button else { return }
        Task { [weak button] in
            for await icon in Observations({ Self.icon(for: monitor.snapshot.fans) }) {
                button?.image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: icon.description)
            }
        }
    }

    /// Closes the panel, whichever way it was opened.
    private func endSession() {
        if let session = statusItem.expandedInterfaceSession {
            session.cancel()
        } else {
            hidePanel()
        }
    }

    /// Opens or closes the panel for an accessibility press. Leaves a running session alone: the system owns it.
    @objc private func buttonPressed() {
        guard statusItem.expandedInterfaceSession == nil else { return }
        if panel.isVisible { hidePanel() } else { showPanel() }
    }

    /// Fan control needs the helper, which the user allows once in System Settings.
    ///
    /// The alert is app-modal on purpose: it answers a click the user just made, and the fans stay with
    /// macOS while it is open, so blocking input to the panel for that moment costs nothing.
    private static func askForApproval() {
        let alert = NSAlert()
        alert.messageText = String(localized: "Vane needs your permission to control the fans")
        alert.informativeText = String(
            localized:
                "Allow Vane to run in the background in System Settings > General > Login Items & Extensions. Reading temperatures and fan speeds doesn't need this."
        )
        alert.addButton(withTitle: String(localized: "Open System Settings"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    func statusItem(_ statusItem: NSStatusItem, didBegin session: NSStatusItemExpandedInterfaceSession) {
        showPanel()
    }

    func statusItemDidEndExpandedInterfaceSession(_ statusItem: NSStatusItem, animated: Bool) {
        hidePanel()
    }

    private func showPanel() {
        // Size the window to its content first so positioning uses the final height.
        panel.layoutIfNeeded()
        positionPanel()
        // Key status keeps controls in their active look; a non-key panel draws them dimmed.
        panel.makeKeyAndOrderFront(nil)
        guard outsideClickMonitor == nil else { return }
        // Vane never becomes the active app, so clicks in other apps reach only a global monitor. The session
        // ends on focus changes the system sees, but a click on the desktop or another app is not guaranteed one.
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in
            MainActor.assumeIsolated { self?.endSession() }
        }
    }

    private func hidePanel() {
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

    // The panel resizes with its content (the custom slider appears, sensors fail); keep its top under the icon.
    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { positionPanel() }
    }

    private struct Icon: Equatable {
        let symbol: String
        let description: String
    }

    /// The icon says who runs the fans, and VoiceOver reads the same.
    private static func icon(for fans: [Fan]) -> Icon {
        if fans.isEmpty { return Icon(symbol: "thermometer.medium", description: "Vane") }
        return fans.allSatisfy(\.isSystemControlled)
            ? Icon(symbol: "fan", description: String(localized: "Vane, fans controlled by macOS"))
            : Icon(symbol: "fan.fill", description: String(localized: "Vane, fans controlled by Vane"))
    }
}

/// Reads the monitor inside SwiftUI, so the panel redraws when a new snapshot arrives.
private struct PanelContent: View {
    let monitor: ThermalMonitor
    let modes: FanModeController
    let openSettings: () -> Void

    var body: some View {
        PanelView(
            snapshot: monitor.snapshot, readsSensors: monitor.failure == nil, modes: modes,
            openSettings: openSettings)
    }
}

/// A borderless panel that floats over the menu bar without activating Vane, like a status menu.
private final class MenuPanel: NSPanel {
    static let cornerRadius: CGFloat = 16

    var onCancel: (() -> Void)?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .popUpMenu
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) {
        onCancel?()
    }
}

/// Liquid Glass behind the panel, so it reads like the system menus.
struct GlassBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSGlassEffectView {
        let view = NSGlassEffectView()
        view.style = .regular
        view.cornerRadius = MenuPanel.cornerRadius
        return view
    }

    func updateNSView(_ view: NSGlassEffectView, context: Context) {}
}
