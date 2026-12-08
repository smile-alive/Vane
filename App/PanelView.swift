import SwiftUI
import VaneCore

/// The menu bar panel: fans, temperatures and app actions.
struct PanelView: View {
    let monitor: ThermalMonitor
    let modes: FanModeController

    private var snapshot: ThermalSnapshot { monitor.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            if monitor.failure != nil {
                Text("无法读取传感器")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                FanSection(fans: snapshot.fans)
                TemperatureRow(snapshot: snapshot)
                if !snapshot.fans.isEmpty {
                    ModeSection(modes: modes, note: modeNote)
                }
            }
            Divider()
                .padding(.horizontal, 4)
            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                HStack {
                    Text("退出 Vane")
                    Spacer()
                    Text("⌘Q").foregroundStyle(.tertiary)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
            .padding(.horizontal, 6)
        }
        .padding(12)
        .frame(width: 300)
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(snapshot.fans.isEmpty ? "温度" : "风扇")
                .font(.headline)
            Spacer()
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 6)
    }

    private var subtitle: String {
        if snapshot.fans.isEmpty { return "无风扇" }
        return snapshot.fans.allSatisfy(\.isSystemControlled) ? "由 macOS 控制" : "Vane 控制中"
    }

    private var modeNote: String? {
        if let error = modes.errorMessage { return error }
        // The helper also hands fans back on its own (safety limit, missing sensors).
        // Allow a few seconds for the first write before calling a mode refused.
        let settled = Date.now.timeIntervalSince(modes.modeChangedAt) > 5
        if modes.mode != .automatic, settled, snapshot.fans.allSatisfy(\.isSystemControlled) {
            return "macOS 暂时没有接受这个模式，风扇正由系统控制。"
        }
        return nil
    }
}

/// The four fan modes, styled like Control Center's Energy Mode.
private struct ModeSection: View {
    let modes: FanModeController
    let note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("风扇模式").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(FanMode.allCases, id: \.self) { mode in
                    ModeButton(mode: mode, isSelected: modes.mode == mode) { modes.select(mode) }
                }
            }
            if let note {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }
}

private struct ModeButton: View {
    let mode: FanMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isSelected ? .white : .primary)
                    .frame(width: 36, height: 36)
                    .background(
                        isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary), in: .circle)
                Text(title).font(.caption)
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var title: String {
        switch mode {
        case .automatic: "自动"
        case .quiet: "安静"
        case .performance: "高性能"
        case .full: "全速"
        }
    }

    private var symbol: String {
        switch mode {
        case .automatic: "a.circle"
        case .quiet: "moon.fill"
        case .performance: "gauge.with.dots.needle.67percent"
        case .full: "wind"
        }
    }
}

/// Lays out 1, 2 or 3+ fans the way the design specifies.
private struct FanSection: View {
    let fans: [Fan]

    var body: some View {
        switch fans.count {
        case 0:
            EmptyView()
        case 1:
            FanTile(fan: fans[0], title: "风扇", isWide: true)
        default:
            HStack(spacing: 8) {
                ForEach(fans) { fan in
                    // Which SMC index is the left or right fan is unverified, so tiles are numbered.
                    FanTile(fan: fan, title: "风扇 \(fan.id + 1)", isWide: false)
                }
            }
        }
    }
}

private struct FanTile: View {
    let fan: Fan
    let title: String
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isWide {
                HStack {
                    icon
                    Text(title).font(.callout)
                    Spacer()
                    speed
                }
            } else {
                icon
                Text(title).font(.caption).foregroundStyle(.secondary)
                speed
            }
            ProgressView(value: fan.fraction)
                .progressViewStyle(.linear)
                .tint(.primary.opacity(0.6))
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
    }

    private var icon: some View {
        Image(systemName: "fan.fill")
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: 26, height: 26)
            .background(Color.accentColor, in: .circle)
    }

    private var speed: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(fan.rpm, format: .number.precision(.fractionLength(0)))
                .font(.title2.weight(.semibold))
                .monospacedDigit()
            Text("rpm").font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct TemperatureRow: View {
    let snapshot: ThermalSnapshot

    var body: some View {
        HStack {
            cell(snapshot.cpu, label: "处理器")
            cell(snapshot.gpu, label: "图形处理器")
            switch snapshot.auxiliary {
            case .battery(let celsius): cell(celsius, label: "电池")
            case .systemChip(let celsius): cell(celsius, label: "系统芯片")
            case nil: cell(nil, label: "系统芯片")
            }
        }
        .padding(.vertical, 12)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }

    private func cell(_ celsius: Double?, label: String) -> some View {
        VStack(spacing: 2) {
            Text(celsius.map { "\(Int($0.rounded()))°" } ?? "--")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
