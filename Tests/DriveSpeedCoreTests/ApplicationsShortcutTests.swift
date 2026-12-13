import Foundation
import Testing
@testable import DriveSpeedCore

@Test func firstLaunchShortcut() throws {
    let fm = FileManager.default
    let id = UUID().uuidString
    let defaults = try #require(UserDefaults(suiteName: id))
    let root = fm.temporaryDirectory.appending(path: id).resolvingSymlinksInPath()
    let shared = root.appending(path: "Applications")
    let local = root.appending(path: "Home/Applications")
    let keg = root.appending(path: "Cellar/drive-speed/1.2.1")
    let bundle = keg.appending(path: "Drive Speed.app")
    let opt = root.appending(path: "opt/drive-speed")
    let link = shared.appending(path: "Drive Speed.app")
    let cask = root.appending(path: "Caskroom/drive-speed-app")
    try fm.createDirectory(at: shared, withIntermediateDirectories: true)
    defer {
        defaults.removePersistentDomain(forName: id)
        try? fm.removeItem(at: root)
    }
    try fm.createDirectory(at: bundle, withIntermediateDirectories: true)
    try fm.createDirectory(at: opt.deletingLastPathComponent(), withIntermediateDirectories: true)
    func install(_ automatic: Bool = true, app: URL? = nil) throws -> URL? {
        try ApplicationsShortcut(prefix: root, bundle: app ?? bundle)
            .install(automatic: automatic, system: shared, personal: local, defaults: defaults)
    }
    #expect(throws: HomebrewInstallation.Failure.self) { try install() }
    try fm.createSymbolicLink(at: opt, withDestinationURL: keg)
    try fm.createDirectory(at: cask, withIntermediateDirectories: true)
    #expect(try install() == nil)
    try fm.removeItem(at: cask)
    try fm.createDirectory(at: link, withIntermediateDirectories: true)
    #expect(throws: POSIXError.self) { try install() }
    #expect(try fm.contentsOfDirectory(atPath: link.path).isEmpty)
    try fm.removeItem(at: link)
    try fm.createSymbolicLink(atPath: link.path, withDestinationPath: "missing")
    #expect(throws: POSIXError.self) { try install() }
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == "missing")
    try fm.removeItem(at: link)

    #expect(try install()?.path == link.path)
    #expect(try fm.destinationOfSymbolicLink(atPath: link.path) == opt.appending(path: "Drive Speed.app").path)
    #expect(try install() == nil)
    #expect(try install(false)?.path == link.path)
    let newer = root.appending(path: "Cellar/drive-speed/1.2.2/Drive Speed.app")
    try fm.createDirectory(at: newer, withIntermediateDirectories: true)
    try fm.removeItem(at: opt)
    try fm.createSymbolicLink(at: opt, withDestinationURL: newer.deletingLastPathComponent())
    #expect(link.resolvingSymlinksInPath().path == newer.path)
    #expect(throws: HomebrewInstallation.Failure.self) { try install(false) }
    try fm.removeItem(at: link)
    #expect(try install(app: newer) == nil)
    #expect(!fm.fileExists(atPath: link.path))
    #expect(try install(false, app: newer)?.path == link.path)

    if getuid() != 0 {
        try fm.removeItem(at: link)
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: shared.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: shared.path) }
        let fallback = try #require(try install(false, app: newer))
        #expect(fallback.path == local.appending(path: "Drive Speed.app").path)
        #expect(fallback.resolvingSymlinksInPath().path == newer.path)
    }
}
