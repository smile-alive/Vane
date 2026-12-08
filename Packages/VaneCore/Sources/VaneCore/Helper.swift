import Foundation
import Security

public enum HelperConstants {
    public static let appIdentifier = "app.vane.Vane"
    public static let helperIdentifier = "app.vane.Vane.helper"
    public static let machServiceName = "app.vane.Vane.helper"
    public static let launchdPlistName = "app.vane.Vane.helper.plist"
}

/// XPC interface the privileged helper exports to the app.
@objc(VaneHelperProtocol)
public protocol HelperProtocol {
    /// Applies a built-in `FanMode` raw value; refuses `custom`, which needs a speed.
    /// Replies nil on success or an error description.
    func setMode(_ mode: String, reply: @escaping @Sendable (String?) -> Void)

    /// Runs the custom mode at a fixed speed, clamped to each fan's firmware limits.
    /// Replies nil on success or an error description.
    func setCustomSpeed(_ rpm: Double, reply: @escaping @Sendable (String?) -> Void)
}

/// Code-signing requirements both sides of the XPC connection check.
public enum CodeSigning {
    /// Team ID this process is signed with; nil when ad-hoc signed.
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

    /// Requirement that matches `identifier` signed by the same team as this process.
    /// Nil when this process has no team, so an ad-hoc build can never talk to the helper.
    public static func requirement(for identifier: String) -> String? {
        teamIdentifier().map {
            "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\($0)\""
        }
    }
}
