import Foundation
import Testing

@testable import VaneCore

/// helper 的 launchd plist 无法引用 Swift 常量，这里校验它与代码中的唯一来源保持一致。
struct HelperPlistTests {
    private let plist: [String: Any]

    init() throws {
        // 从本文件位置回到仓库根目录：Tests/VaneCoreTests -> Tests -> VaneCore -> Packages -> 仓库根。
        let url = URL(filePath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Helper/\(HelperConstants.launchdPlistName)")
        let data = try Data(contentsOf: url)
        plist = try #require(try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
    }

    @Test func labelAndMachServiceMatchHelperConstants() {
        #expect(plist["Label"] as? String == HelperConstants.helperIdentifier)
        #expect((plist["MachServices"] as? [String: Bool])?.keys.sorted() == [HelperConstants.machServiceName])
        #expect(plist["AssociatedBundleIdentifiers"] as? [String] == [HelperConstants.appIdentifier])
    }

    @Test func shutdownRetryEndsBeforeLaunchdKillsTheHelper() throws {
        let exitTimeOut = try #require(plist["ExitTimeOut"] as? Int)
        #expect(FanController.shutdownRetryLimit < .seconds(exitTimeOut))
    }
}
