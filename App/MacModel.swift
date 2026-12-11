import IOKit
import SwiftUI

/// 读取 Mac 的市场型号名称，如「关于本机」中显示的 "Mac Studio (2025)"。
enum MacModel {
    /// Apple Silicon 在设备树中公开该名称，系统没有对应的公开 API。
    static let name: String? = {
        let product = IORegistryEntryFromPath(kIOMainPortDefault, "IODeviceTree:/product")
        guard product != MACH_PORT_NULL else { return nil }
        defer { IOObjectRelease(product) }
        guard
            let data = IORegistryEntryCreateCFProperty(product, "product-name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Data
        else { return nil }
        // 该属性为以 NUL 结尾的 C 字符串。
        return String(decoding: data.prefix { $0 != 0 }, as: UTF8.self)
    }()
}
