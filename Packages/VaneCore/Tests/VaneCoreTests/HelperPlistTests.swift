import Foundation
import Testing

@testable import VaneCore

struct HelperPlistTests {
    private let plist: [String: Any]

    init() throws {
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

    @Test func launchdRestartsAKilledHelperOnlyAfterItHasBeenUsed() throws {
        let keepAlive = try #require(plist["KeepAlive"] as? [String: Bool])
        #expect(keepAlive["SuccessfulExit"] == false)
        #expect(keepAlive["AfterInitialDemand"] == true)
    }

    @Test func shutdownRetryEndsBeforeLaunchdKillsTheHelper() throws {
        let exitTimeOut = try #require(plist["ExitTimeOut"] as? Int)
        #expect(FanController.shutdownRetryLimit < .seconds(exitTimeOut))
    }
}
