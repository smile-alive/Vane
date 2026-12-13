import Observation
import VaneCore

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
        // 恢复自定义模式前需要先取得转速范围。
        refresh()
        // 实测单轮读取不足 1 毫秒，若出现主线程卡顿再移到后台。
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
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
