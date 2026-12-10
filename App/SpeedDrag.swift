import SwiftUI

/// The slider's value while a drag is in progress, nil otherwise. Shared by the slider and the custom
/// button; as an observable object, only those two redraw on each move, not the whole section.
@MainActor @Observable
final class SpeedDrag {
    var value: Double?

    /// The nearest 5% step. Only the shown and saved speed snap: snapping the thumb mid-drag fights the
    /// pointer and makes the value flicker between neighbouring steps.
    func step(saved: Double) -> Double { ((value ?? saved) * 20).rounded() / 20 }
}
