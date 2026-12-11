import Observation
import VaneCore

/// 定时轮询硬件传感器并向 UI 发布最新快照。
@MainActor
@Observable
final class ThermalMonitor {
    private(set) var snapshot = ThermalSnapshot()
    private(set) var failure: SMCError?

    @ObservationIgnored private let reader: ThermalReader?
    @ObservationIgnored private var polling: Task<Void, Never>?

    init(interval: Duration = .seconds(2)) {
        do {
            reader = try ThermalReader()
        } catch {
            reader = nil
            failure = error
            return
        }
        // 立即读取一次，让启动时恢复模式已有风扇转速范围。
        refresh()
        // 数十次 SMC 读取耗时不足 1 毫秒，因此直接在 main actor 执行。
        // 若 Instruments 中出现卡顿再移至后台 actor。
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                // monitor 释放后停止轮询。
                guard let self else { return }
                self.refresh()
            }
        }
    }

    isolated deinit {
        polling?.cancel()
    }

    private func refresh() {
        guard let reader else { return }
        snapshot = reader.snapshot()
    }
}
