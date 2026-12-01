import Foundation
import Testing
import GitCore

private func infoPlist() throws -> [String: Any] {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let data = try Data(contentsOf: root.appendingPathComponent("resources/Info.plist", isDirectory: false))
    return try #require(PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any])
}

private func urlType() throws -> [String: Any] {
    let types = try #require(infoPlist()["CFBundleURLTypes"] as? [[String: Any]])
    try #require(types.count == 1)
    return types[0]
}

@Suite struct AppIdentityTests {
    @Test func infoPlistsBundleIdentifierIsTheBundleID() throws {
        #expect(try infoPlist()["CFBundleIdentifier"] as? String == AppIdentity.bundleID)
    }

    @Test func infoPlistsURLTypeIsNamedByTheBundleID() throws {
        #expect(try urlType()["CFBundleURLName"] as? String == AppIdentity.bundleID)
    }

    @Test func infoPlistsURLTypeHoldsOnlyTheScheme() throws {
        #expect(try urlType()["CFBundleURLSchemes"] as? [String] == [AppIdentity.urlScheme])
    }
}
