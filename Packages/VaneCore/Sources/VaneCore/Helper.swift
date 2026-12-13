import Foundation
import Security

public enum HelperConstants {
    public static let appIdentifier = "app.vane.Vane"
    public static let helperIdentifier = "app.vane.Vane.helper"
    public static let machServiceName = "app.vane.Vane.helper"
    public static let launchdPlistName = "app.vane.Vane.helper.plist"
}

/// helper 成功时回复 `nil`，失败时回复错误描述。
@objc(VaneHelperProtocol)
public protocol HelperProtocol {
    /// 传入 `FanMode.rawValue`。自定义模式需要转速，请调用 `setCustomSpeed`。
    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void)

    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void)
}

public enum CodeSigning {
    public static func teamIdentifier() -> String? {
        var code: SecCode?
        var staticCode: SecStaticCode?
        var info: CFDictionary?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
            SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
            SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
                == errSecSuccess
        else { return nil }
        return (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String
    }

    /// 双方必须由同一团队签名。拿不到 Team ID 时，调用方必须拒绝连接。
    public static func requirement(for identifier: String) -> String? {
        teamIdentifier().map {
            "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\($0)\""
                + developerIDClause
        }
    }

    #if DEVELOPER_ID
        // 两个 OID 分别标识 Developer ID 中间证书和 Developer ID Application 叶证书。
        private static let developerIDClause =
            " and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]"
    #else
        private static let developerIDClause = ""
    #endif
}
