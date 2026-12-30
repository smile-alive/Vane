import IOKit
import SwiftUI

enum MacModel {
    static let name: String? = {
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard product != MACH_PORT_NULL else { return nil }
        defer { IOObjectRelease(product) }
        guard
            let data = IORegistryEntryCreateCFProperty(product, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data
        else { return nil }
        // product-name 是以 NUL 结尾的 C 字符串。
        return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }()
}
