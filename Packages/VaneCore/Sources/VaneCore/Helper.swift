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
    /// Builds for distribution also require a Developer ID certificate: Debug builds carry get-task-allow, so
    /// another process of the same user could inject one and drive the helper through it. Local builds signed
    /// with Apple Development leave that out and accept any certificate of the team; their Release builds
    /// drop get-task-allow (project.yml).
    public static func requirement(for identifier: String) -> String? {
        teamIdentifier().map {
            "identifier \"\(identifier)\" and anchor apple generic and certificate leaf[subject.OU] = \"\($0)\""
                + developerIDClause
        }
    }

    // Set by `make package DEVELOPER_ID=1`, which passes the condition to every target, the package included.
    #if DEVELOPER_ID
        /// Apple's OIDs for the Developer ID intermediate and Developer ID Application leaf certificates.
        private static let developerIDClause =
            " and certificate 1[field.1.2.840.113635.100.6.2.6] and certificate leaf[field.1.2.840.113635.100.6.1.13]"
    #else
        private static let developerIDClause = ""
    #endif
}
