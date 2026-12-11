import CSensors
import Foundation
import IOKit

public enum SMCError: Error, Equatable {
    case unavailable(kern_return_t)
    case keyNotFound(String)
    case readFailed(String, kern_return_t)
    case writeFailed(String, kern_return_t)
    case unsupportedType(String, String)
}

/// 单个 SMC key 的原始值。
public struct SMCValue: Equatable, Sendable {
    public let key: String
    public let type: String
    public let bytes: [UInt8]

    public init(key: String, type: String, bytes: [UInt8]) {
        self.key = key
        self.type = type
        self.bytes = bytes
    }

    /// 解析 Apple Silicon Mac 用于风扇和温度的 SMC 数值类型；不支持的类型返回 `nil`。
    public var number: Double? {
        switch type {
        case "flt ":
            guard bytes.count == 4 else { return nil }
            // Apple Silicon 上浮点数采用小端序存储，与其他 SMC 类型不同。
            let bits = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16 | UInt32(bytes[3]) << 24
            return Double(Float(bitPattern: bits))
        case "ui8 ", "flag":
            return bytes.first.map(Double.init)
        case "ui16":
            return bigEndian(2).map(Double.init)
        case "ui32":
            return bigEndian(4).map(Double.init)
        case "si8 ":
            return bytes.first.map { Double(Int8(bitPattern: $0)) }
        case "si16":
            return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) }
        case "sp78":
            return bigEndian(2).map { Double(Int16(truncatingIfNeeded: $0)) / 256 }
        case "fpe2":
            return bigEndian(2).map { Double($0) / 4 }
        default:
            return nil
        }
    }

    /// 将 `number` 按 `type` 编码为 SMC 字节序列；不支持写入的类型返回 `nil`。
    public static func encode(_ number: Double, type: String) -> [UInt8]? {
        switch type {
        case "flt ":
            let bits = Float(number).bitPattern
            return (0..<4).map { UInt8(truncatingIfNeeded: bits >> ($0 * 8)) }
        case "ui8 ", "flag":
            guard (0...255).contains(number) else { return nil }
            return [UInt8(number)]
        default:
            return nil
        }
    }

    private func bigEndian(_ count: Int) -> UInt32? {
        guard bytes.count == count else { return nil }
        return bytes.reduce(0) { $0 << 8 | UInt32($1) }
    }
}

enum FourCC {
    static func code(_ string: String) -> UInt32 {
        let scalars = Array(string.utf8)
        precondition(scalars.count == 4, "SMC keys are exactly four ASCII characters: \(string)")
        return scalars.reduce(0) { $0 << 8 | UInt32($1) }
    }

    static func isPrintable(_ code: UInt32) -> Bool {
        (0..<4).allSatisfy { (0x20...0x7E).contains(UInt8(truncatingIfNeeded: code >> ($0 * 8))) }
    }

    static func string(_ code: UInt32) -> String {
        let bytes = (0..<4).map { UInt8(truncatingIfNeeded: code >> (24 - $0 * 8)) }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// 连接 AppleSMC 驱动。读取无需特权，写入风扇目标转速仅在特权 helper 中执行。
public final class SMC {
    private let connection: io_connect_t

    public init() throws(SMCError) {
        var connection: io_connect_t = 0
        let result = vane_smc_open(&connection)
        guard result == kIOReturnSuccess else { throw .unavailable(result) }
        self.connection = connection
    }

    deinit {
        vane_smc_close(connection)
    }

    public func read(_ key: String) throws(SMCError) -> SMCValue {
        var raw = VaneSMCValue()
        let result = vane_smc_read(connection, FourCC.code(key), &raw)
        if result == kIOReturnNotFound { throw .keyNotFound(key) }
        guard result == kIOReturnSuccess else { throw .readFailed(key, result) }
        let bytes = withUnsafeBytes(of: raw.bytes) { Array($0.prefix(Int(raw.size))) }
        return SMCValue(key: key, type: FourCC.string(raw.type), bytes: bytes)
    }

    /// 按 key 自身的数据类型写入 `number`。非 root 进程调用将失败。
    public func write(_ key: String, number: Double) throws(SMCError) {
        let type = try read(key).type
        guard let bytes = SMCValue.encode(number, type: type) else { throw .unsupportedType(key, type) }
        let result = vane_smc_write(connection, FourCC.code(key), bytes, UInt32(bytes.count))
        guard result == kIOReturnSuccess else { throw .writeFailed(key, result) }
    }

    /// 返回 `key` 的数值；key 不存在或非数值类型时返回 `nil`。
    public func number(_ key: String) -> Double? {
        try? read(key).number
    }

    /// 返回固件暴露的所有可打印 key，供传感器发现与 `vane-probe` 使用。
    public func allKeys() -> [String] {
        guard let count = number("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            var key: UInt32 = 0
            // 跳过含非 ASCII 字节的 key。FourCC.string 会做有损解码，调用方回读时 FourCC.code 会触发 trap。
            guard vane_smc_key_at(connection, index, &key) == kIOReturnSuccess, FourCC.isPrintable(key) else {
                return nil
            }
            return FourCC.string(key)
        }
    }
}
