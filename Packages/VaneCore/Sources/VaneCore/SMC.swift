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

/// Raw value of one SMC key.
public struct SMCValue: Equatable, Sendable {
    public let key: String
    public let type: String
    public let bytes: [UInt8]

    public init(key: String, type: String, bytes: [UInt8]) {
        self.key = key
        self.type = type
        self.bytes = bytes
    }

    /// Numeric value for the data types Apple Silicon Macs use for fans and temperatures.
    /// Returns nil for types Vane does not interpret.
    public var number: Double? {
        switch type {
        case "flt ":
            guard bytes.count == 4 else { return nil }
            // Apple Silicon stores floats little-endian, unlike every other SMC type.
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

    /// Bytes that store `number` in an SMC key of `type`. Nil for types Vane does not write.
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

/// Read-only connection to the AppleSMC driver. Reading needs no privileges;
/// writing fan targets happens only in the privileged helper.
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

    /// Writes `number` in the key's own data type. Fails unless the process runs as root.
    public func write(_ key: String, number: Double) throws(SMCError) {
        let type = try read(key).type
        guard let bytes = SMCValue.encode(number, type: type) else { throw .unsupportedType(key, type) }
        let result = vane_smc_write(connection, FourCC.code(key), bytes, UInt32(bytes.count))
        guard result == kIOReturnSuccess else { throw .writeFailed(key, result) }
    }

    /// Numeric value of `key`, or nil when the key is missing or not numeric.
    public func number(_ key: String) -> Double? {
        try? read(key).number
    }

    /// Every key the firmware exposes. Used for sensor discovery and by vane-probe.
    public func allKeys() -> [String] {
        guard let count = number("#KEY") else { return [] }
        return (0..<UInt32(count)).compactMap { index in
            var key: UInt32 = 0
            // Keys travel as Strings, and FourCC.string is lossy for non-ASCII bytes; such a key could not be
            // read back (FourCC.code traps on it), so it is skipped rather than handed out.
            guard vane_smc_key_at(connection, index, &key) == kIOReturnSuccess, FourCC.isPrintable(key) else {
                return nil
            }
            return FourCC.string(key)
        }
    }
}
