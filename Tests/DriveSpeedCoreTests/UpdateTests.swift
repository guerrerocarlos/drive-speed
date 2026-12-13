import Foundation
import Testing
@testable import DriveSpeedCore

@Test func numericReleaseComparison() throws {
    let current = try #require(ReleaseVersion("1.9.12"))
    #expect(current < ReleaseVersion("1.10.0")!)
    #expect(current > ReleaseVersion("1.9.2")!)
    #expect(current == ReleaseVersion("1.9.12"))
    for invalid in ["1.0", "0.02.0", "1.1.-1", "1.2.0-beta", "1.0.0.1", "1.2.3\n", "1.2.3; echo"] {
        #expect(ReleaseVersion(invalid) == nil)
    }
}

@Test func onlyStableGitHubReleases() throws {
    func parse(tag: String, draft: Bool = false, prerelease: Bool = false) throws -> ReleaseVersion {
        let data = try JSONSerialization.data(withJSONObject: ["tag_name": tag, "draft": draft, "prerelease": prerelease])
        return try ReleaseVersion.decodeRelease(data)
    }
    #expect(try parse(tag: "v1.1.0").description == "1.1.0")
    #expect(throws: URLError.self) { try parse(tag: "v2.0.0", draft: true) }
    #expect(throws: URLError.self) { try parse(tag: "v2.0.0", prerelease: true) }
    #expect(throws: URLError.self) { try parse(tag: "2.0.0") }
    #expect(throws: URLError.self) { try parse(tag: "v1.2.0+extra") }
}

@Test func homebrewOwnershipAndRelaunchChecks() throws {
    let fm = FileManager.default
    let prefix = fm.temporaryDirectory.appending(path: UUID().uuidString).resolvingSymlinksInPath()
    let keg = prefix.appending(path: "Cellar/drive-speed/1.1.0")
    let app = keg.appending(path: "Drive Speed.app")
    let contents = app.appending(path: "Contents")
    try fm.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
    defer { try? fm.removeItem(at: prefix) }
    try fm.createDirectory(at: prefix.appending(path: "opt"), withIntermediateDirectories: true)
    try fm.createSymbolicLink(at: prefix.appending(path: "opt/drive-speed"), withDestinationURL: keg)
    #expect(HomebrewInstallation(app: app) == nil)
    #expect(!HomebrewInstallation.isManaged(app, prefix: prefix))
    func receipt(_ tap: String, spec: String = "stable") throws {
        let data = try JSONSerialization.data(withJSONObject: ["source": ["tap": tap, "spec": spec]])
        try data.write(to: keg.appending(path: "INSTALL_RECEIPT.json"))
    }
    try receipt("someone/else")
    #expect(!HomebrewInstallation.isManaged(app, prefix: prefix))
    try receipt("guerrerocarlos/drive-speed", spec: "head")
    #expect(!HomebrewInstallation.isManaged(app, prefix: prefix))
    try receipt("guerrerocarlos/drive-speed")
    #expect(HomebrewInstallation.isManaged(app, prefix: prefix))
    try receipt("guerrerocarlos/tap", spec: "head")
    #expect(!HomebrewInstallation.isManaged(app, prefix: prefix))
    try receipt("guerrerocarlos/tap")
    #expect(HomebrewInstallation.isManaged(app, prefix: prefix))
    #expect(HomebrewInstallation.arguments == ["upgrade", "guerrerocarlos/tap/drive-speed"])

    let minimum = ReleaseVersion("1.1.0")!
    func bundle(_ version: String, id: String = "local.drivespeed.app") throws {
        let data = try PropertyListSerialization.data(fromPropertyList: [
            "CFBundleIdentifier": id, "CFBundleExecutable": "DriveSpeed", "CFBundleShortVersionString": version
        ], format: .xml, options: 0)
        try data.write(to: contents.appending(path: "Info.plist"))
    }
    func check() throws -> URL { try HomebrewInstallation.verifiedCandidate(prefix: prefix, minimum: minimum) }
    try bundle("1.1.0")
    #expect(throws: HomebrewInstallation.Failure.self) { try check() }
    try fm.copyItem(at: URL(filePath: "/usr/bin/true"), to: contents.appending(path: "MacOS/DriveSpeed"))
    try bundle("1.0.9")
    #expect(throws: HomebrewInstallation.Failure.self) { try check() }
    try bundle("1.1.0", id: "other.app")
    #expect(throws: HomebrewInstallation.Failure.self) { try check() }
    try bundle("1.1.0")
    #expect(try check().path == app.path)
    #expect(throws: HomebrewInstallation.Failure.self) {
        try HomebrewInstallation.verifiedCandidate(prefix: prefix, minimum: ReleaseVersion("1.1.1")!)
    }
    try bundle("1.2.0")
    #expect(throws: HomebrewInstallation.Failure.self) { try check() }
}
