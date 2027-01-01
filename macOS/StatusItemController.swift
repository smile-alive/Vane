import AppKit
import ServiceManagement
import SwiftUI
import VaneCore

final class StatusItemController: NSObject, NSWindowDelegate, NSStatusItemExpandedInterfaceDelegate {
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
            .background { GlassBackground() }
            .clipShape(.rect(cornerRadius: MenuPanel.cornerRadius))
        )
        // 这里使用 .preferredContentSize 会循环触发布局。
        panel.contentViewController = content
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.endSession() }

        statusItem.expandedInterfaceDelegate = self
        // VoiceOver 的按压操作不会启动扩展界面会话，需要单独响应。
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
            for await icon in Observations({ Self.icon(for: monitor.snapshot.fanControl) }) {
                button?.image = NSImage(systemSymbolName: icon.symbol, accessibilityDescription: icon.description)
            }
        }
    }

    func closePanel() {
        hidePanel()
        endSession()
    }

    private func endSession() {
        if let session = statusItem.expandedInterfaceSession {
            session.cancel()
        } else {
            hidePanel()
        }
    }

    @objc private func buttonPressed() {
        guard statusItem.expandedInterfaceSession == nil else { return }
        if panel.isVisible { hidePanel() } else { showPanel() }
    }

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
        panel.layoutIfNeeded()
        positionPanel()
        panel.makeKeyAndOrderFront(nil)
        guard outsideClickMonitor == nil else { return }
        // 点击桌面或其他应用未必改变焦点，不能只靠会话结束来关闭面板。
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

    // macOS 27 原生状态菜单与菜单栏的实测间距。
    private static let menuGap: CGFloat = 1

    private func positionPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window, let screen = buttonWindow.screen
        else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let visible = screen.visibleFrame
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: buttonWindow.frame.minY - Self.menuGap))
    }

    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { positionPanel() }
    }

    private struct Icon: Equatable {
        let symbol: String
        let description: String
    }

    private static func icon(for control: FanControl) -> Icon {
        switch control {
        case .noFans:
            Icon(symbol: "thermometer.medium", description: "Vane")
        case .system:
            Icon(symbol: "fan", description: String(localized: "Vane, fans controlled by macOS"))
        case .vaneOrUnknown:
            Icon(symbol: "fan.fill", description: String(localized: "Vane, fans controlled by Vane"))
        }
    }
}
