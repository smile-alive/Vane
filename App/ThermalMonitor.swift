import Observation
import VaneCore

/// Polls the hardware and publishes the latest snapshot to the UI.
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
        // The first reading is taken now, so a mode restored at launch already knows the fans' range.
        refresh()
        // shortcut: reads run on the main actor (a few dozen SMC calls, well under 1 ms);
        // move to a background actor if a tick ever shows up in Instruments.
        polling = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: interval)
                // Ends the loop once the monitor is gone, instead of polling for nobody.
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
