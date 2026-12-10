import IOKit
import SwiftUI

/// The Mac's marketing name, such as "Mac Studio (2025)", as About This Mac shows it.
enum MacModel {
    /// Apple Silicon publishes the name in the device tree; there is no public API for it.
    static let name: String? = {
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard product != MACH_PORT_NULL else { return nil }
        defer { IOObjectRelease(product) }
        guard
            let data = IORegistryEntryCreateCFProperty(product, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data
        else { return nil }
        // The property is a NUL-terminated C string.
        return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }()
}
