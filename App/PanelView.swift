import SwiftUI
import VaneCore

/// The menu bar panel: fans, temperatures, fan modes and app actions.
struct PanelView: View {
    let monitor: ThermalMonitor
    let modes: FanModeController
    /// Closes the panel.
    let dismiss: () -> Void

    @Environment(\.openSettings) private var openSettings

    private var snapshot: ThermalSnapshot { monitor.snapshot }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if monitor.failure != nil {
                Text("Can't read sensors")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 60)
            } else {
                FanSection(fans: snapshot.fans)
                TemperatureRow(snapshot: snapshot)
                if !snapshot.fans.isEmpty {
                    ModeSection(modes: modes)
                }
            }
            // App actions go last, under a separator, as in the system's own panels (Wi-Fi, Bluetooth).
            Divider()
                .padding(.horizontal, 6)
            VStack(spacing: 0) {
                MenuRow(title: "Settings…", shortcut: ",") {
                    dismiss()
                    // A menu bar app is never frontmost on its own; without this the window opens behind others.
                    NSApp.activate()
                    openSettings()
                }
                MenuRow(title: "Quit", shortcut: "q") {
                    NSApp.terminate(nil)
                }
            }
        }
        .padding(12)
        .frame(width: 300)
    }
}

/// A menu-item row: title, shortcut, and the accent highlight menus show under the pointer.
private struct MenuRow: View {
    let title: LocalizedStringKey
    let shortcut: Character
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title)
                Spacer()
                Text(verbatim: "⌘\(String(shortcut).uppercased())")
                    .foregroundStyle(isHovered ? AnyShapeStyle(.white.opacity(0.8)) : AnyShapeStyle(.tertiary))
            }
            .foregroundStyle(isHovered ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(isHovered ? Color.accentColor : .clear, in: .rect(cornerRadius: 6))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(shortcut))
        .onHover { isHovered = $0 }
    }
}

/// The fan modes, styled like Control Center's Energy Mode.
private struct ModeSection: View {
    let modes: FanModeController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Fan Mode").font(.caption).foregroundStyle(.secondary)
            HStack {
                ForEach(FanMode.allCases, id: \.self) { mode in
                    ModeButton(mode: mode, isSelected: modes.mode == mode) { modes.select(mode) }
                }
            }
            // Options expand inside the panel, as in Control Center, rather than in a menu off a toggle.
            if modes.mode == .custom {
                SpeedSlider(modes: modes)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }
}

/// Shown under the mode buttons while the custom mode runs. The value follows the thumb as it moves;
/// the helper gets it when the drag ends, so a drag sends one speed rather than dozens.
private struct SpeedSlider: View {
    let modes: FanModeController

    @State private var value: Double?

    /// The nearest 10% step. Only the label and the saved speed snap: snapping the thumb mid-drag fights
    /// the pointer and makes the value flicker between neighbouring steps.
    private var step: Double { ((value ?? modes.customSpeed) * 10).rounded() / 10 }

    var body: some View {
        HStack(spacing: 8) {
            // No `step:`: on macOS it draws a mark under every step; marks sit every 25% instead.
            Slider(
                value: Binding(get: { value ?? modes.customSpeed }, set: { value = $0 }),
                in: 0...1
            ) {
                Text("Fan Speed")
            } ticks: {
                SliderTickContentForEach([0, 0.25, 0.5, 0.75, 1.0], id: \.self) { mark in
                    SliderTick(mark)
                }
            } onEditingChanged: { editing in
                guard !editing, value != nil else { return }
                modes.setCustomSpeed(step)
                value = nil
            }
            .labelsHidden()
            // The widest value, hidden, sets the width, so the slider stays put when the text grows to 100%.
            ZStack(alignment: .trailing) {
                Text(1.0, format: .percent).hidden()
                Text(step, format: .percent.precision(.fractionLength(0)))
            }
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            // The slider's drag runs in an animation, and the label inherits it: for a frame the old and
            // new text are both laid out and the number slides sideways. Swap the text without animating.
            .contentTransition(.identity)
            .transaction { $0.animation = nil }
        }
    }
}

private struct ModeButton: View {
    let mode: FanMode
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ModeLabel(mode: mode, isSelected: isSelected)
        }
        .buttonStyle(.plain)
    }
}

private struct ModeLabel: View {
    let mode: FanMode
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(isSelected ? .white : .primary)
                .frame(width: 36, height: 36)
                .background(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.fill.secondary), in: .circle)
            // Fixed size, not a scale factor: labels must keep one size whatever the panel layout does.
            // Five buttons share 276 pt; the longest English label overhangs its column by a point or two.
            Text(title).font(.caption).fixedSize()
        }
        .frame(maxWidth: .infinity)
        .contentShape(.rect)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var title: LocalizedStringKey {
        switch mode {
        case .automatic: "Automatic"
        case .quiet: "Quiet"
        case .performance: "Performance"
        case .full: "Full Speed"
        case .custom: "Custom"
        }
    }

    private var symbol: String {
        switch mode {
        case .automatic: "a.circle"
        case .quiet: "moon.fill"
        case .performance: "gauge.with.dots.needle.67percent"
        case .full: "wind"
        case .custom: "slider.horizontal.3"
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
            FanTile(fan: fans[0], title: "Fan", isWide: true)
        default:
            // Two tiles per row: at 300 pt a third tile no longer fits a four-digit speed.
            // An odd last tile spans the row rather than leaving a gap.
            Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                ForEach(Array(stride(from: 0, to: fans.count, by: 2)), id: \.self) { start in
                    GridRow {
                        ForEach(fans[start..<min(start + 2, fans.count)]) { fan in
                            // Which SMC index is the left or right fan is unverified, so tiles are numbered.
                            FanTile(fan: fan, title: "Fan \(fan.id + 1)", isWide: false)
                                .gridCellColumns(start + 1 == fans.count ? 2 : 1)
                        }
                    }
                }
            }
        }
    }
}

private struct FanTile: View {
    let fan: Fan
    let title: LocalizedStringKey
    let isWide: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if isWide {
                HStack {
                    Text(title).font(.callout)
                    Spacer()
                    speed
                }
            } else {
                // No glyph: the status item above already shows a fan, and an accent circle reads as
                // a Control Center toggle that is on, which these tiles are not.
                Text(title).font(.caption).foregroundStyle(.secondary)
                speed
            }
            SpeedBar(fraction: fan.fraction)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
        .accessibilityElement(children: .combine)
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

/// How fast a fan runs within its range, drawn like Control Center's volume and brightness bars:
/// a white fill on a grey track, which stays legible on glass where a tinted ProgressView washed out.
private struct SpeedBar: View {
    let fraction: Double

    var body: some View {
        Capsule()
            .fill(.fill.secondary)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(.white)
                        // At least as wide as tall, so a fan at its minimum still shows a dot.
                        .frame(width: max(proxy.size.height, proxy.size.width * fraction))
                }
            }
            .frame(height: 6)
            .animation(.smooth, value: fraction)
            .accessibilityElement()
            .accessibilityValue(Text(fraction, format: .percent.precision(.fractionLength(0))))
    }
}

private struct TemperatureRow: View {
    let snapshot: ThermalSnapshot

    @AppStorage(TemperatureUnit.storageKey) private var unit = TemperatureUnit.system

    var body: some View {
        HStack {
            cell(snapshot.cpu, label: "CPU")
            cell(snapshot.gpu, label: "GPU")
            switch snapshot.auxiliary {
            case .battery(let celsius): cell(celsius, label: "Battery")
            case .systemChip(let celsius): cell(celsius, label: "SoC")
            case nil: cell(nil, label: "SoC")
            }
        }
        .padding(.vertical, 12)
        .background(.fill.tertiary, in: .rect(cornerRadius: 16))
    }

    private func cell(_ celsius: Double?, label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(verbatim: unit.format(celsius, hidesScale: true))
                .font(.title3.weight(.semibold))
                .monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}
