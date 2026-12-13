import AppKit
import ServiceManagement
import SwiftUI
import VaneCore

/// 管理菜单栏图标及其面板。点击图标打开面板，符合人机界面指南对菜单栏附加项的规范。
/// 因风扇卡片和模式按钮无法放入标准菜单，此处使用自定义面板替代。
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
            .background { GlassBackground() }
            .clipShape(.rect(cornerRadius: MenuPanel.cornerRadius))
        )
        // 依赖默认的最小与最大约束让窗口贴合视图尺寸，.preferredContentSize 在此处会循环触发布局。
        panel.contentViewController = content
        panel.delegate = self
        // 按 Esc 关闭面板，与状态菜单一致。
        panel.onCancel = { [weak self] in self?.endSession() }

        // 点击图标启动扩展界面会话。系统负责高亮图标、管理键盘焦点并在再次点击时结束会话，
        // 代理只需显示与隐藏面板。
        statusItem.expandedInterfaceDelegate = self
        // 辅助技术通过按压而非点击触发按钮，按压不会启动会话，导致 VoiceOver 和自动化工具无法打开面板。
        // 此 action 处理按压操作，普通点击仍由会话处理。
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

    /// 无论面板以何种方式打开，都将其关闭。
    private func endSession() {
        if let session = statusItem.expandedInterfaceSession {
            session.cancel()
        } else {
            hidePanel()
        }
    }

    /// 响应辅助功能按压，切换面板显示或隐藏。系统会话活跃时忽略按压。
    @objc private func buttonPressed() {
        guard statusItem.expandedInterfaceSession == nil else { return }
        if panel.isVisible { hidePanel() } else { showPanel() }
    }

    /// 提示用户在系统设置中允许 helper 运行来控制风扇。
    ///
    /// 弹窗为应用模态，直接响应用户点击。弹窗打开期间 macOS 保持对风扇的控制。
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
        // 先按内容确定窗口尺寸，按最终高度定位。
        panel.layoutIfNeeded()
        positionPanel()
        // 设为 key 窗口，让控件保持激活外观，非 key 面板会将其绘暗。
        panel.makeKeyAndOrderFront(nil)
        guard outsideClickMonitor == nil else { return }
        // Vane 不会成为活跃应用，其他应用中的点击只能靠全局监听器捕获。
        // 系统感知到焦点切换时会结束会话，但点击桌面或其他应用未必触发焦点变化。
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

    /// 菜单栏底部到原生状态菜单顶部的垂直间距，在 macOS 27 上实测得出。
    /// 相对状态栏窗口而非按钮定位，因为按钮高度会随内容变化。
    private static let menuGap: CGFloat = 1

    /// 将面板定位在状态栏图标下方，样式对齐原生菜单，且不超出屏幕范围。
    private func positionPanel() {
        guard let button = statusItem.button, let buttonWindow = button.window, let screen = buttonWindow.screen
        else { return }
        let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let size = panel.frame.size
        let visible = screen.visibleFrame
        let x = min(max(anchor.midX - size.width / 2, visible.minX + 8), visible.maxX - size.width - 8)
        panel.setFrameTopLeftPoint(NSPoint(x: x, y: buttonWindow.frame.minY - Self.menuGap))
    }

    // 内容尺寸变化时重新定位面板，例如展开自定义滑块或传感器读取失败时。
    func windowDidResize(_ notification: Notification) {
        if panel.isVisible { positionPanel() }
    }

    private struct Icon: Equatable {
        let symbol: String
        let description: String
    }

    /// 根据当前风扇控制方选择状态栏图标与 VoiceOver 描述。
    private static func icon(for fans: [Fan]) -> Icon {
        if fans.isEmpty { return Icon(symbol: "thermometer.medium", description: "Vane") }
        return fans.allSatisfy { $0.isSystemControlled == true }
            ? Icon(symbol: "fan", description: String(localized: "Vane, fans controlled by macOS"))
            : Icon(symbol: "fan.fill", description: String(localized: "Vane, fans controlled by Vane"))
    }
}
