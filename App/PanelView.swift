import SwiftUI
import VaneCore

/// The menu bar panel: fans, temperatures and app actions.
struct PanelView: View {
    let monitor: ThermalMonitor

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
