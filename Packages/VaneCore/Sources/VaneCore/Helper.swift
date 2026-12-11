import Foundation
import Security

public enum HelperConstants {
    public static let appIdentifier = "app.vane.Vane"
    public static let helperIdentifier = "app.vane.Vane.helper"
    public static let machServiceName = "app.vane.Vane.helper"
    public static let launchdPlistName = "app.vane.Vane.helper.plist"
}

/// 定义特权 helper 暴露给 app 的 XPC 接口。
@objc(VaneHelperProtocol)
public protocol HelperProtocol {
    /// 应用内置 `FanMode` 的 raw value；拒绝 `custom`，因为该模式需要指定转速。
    /// 成功时回复 `nil`，失败时回复错误描述。
    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void)

    /// 以固定转速运行自定义模式，转速会夹紧在各风扇固件上下限内。
    /// 成功时回复 `nil`，失败时回复错误描述。
    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void)
}

/// 构造 XPC 连接两端校验所用的代码签名要求。
public enum CodeSigning {
    /// 返回当前进程签名所用的 Team ID；ad-hoc 构建返回 `nil`。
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

    /// 返回要求匹配 `identifier` 且与当前进程同一团队签名的代码签名表达式。
    /// 当前进程无 Team ID 时返回 `nil`，防止 ad-hoc 构建连接 helper。
    /// 分发构建额外要求 Developer ID 证书。Debug 构建带有 `get-task-allow`，同用户的其他进程可借此注入并控制 helper。
    /// 本地 Apple Development 构建接受同团队的任意证书，其 Release 配置已在 `project.yml` 中移除 `get-task-allow`。
    public static func requirement(for identifier: String) -> String? {
        teamIdentifier().map {
            "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\($0)\""
                + developerIDClause
        }
    }

    // 由 `make package DEVELOPER_ID=1` 注入，会传递到包含本 package 在内的所有 target。
    #if DEVELOPER_ID
        /// Apple Developer ID 中间证书与 Developer ID Application 叶证书对应的 OID。
        private static let developerIDClause =
            " and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]"
    #else
        private static let developerIDClause = ""
    #endif
}
