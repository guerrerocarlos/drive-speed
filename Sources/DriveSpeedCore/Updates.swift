import Foundation

public struct ReleaseVersion: Comparable, Sendable, CustomStringConvertible {
    private let numbers: [Int]

    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else { return nil }
        var values: [Int] = []
        for part in parts {
            guard let number = Int(part), number >= 0, String(number) == part else { return nil }
            values.append(number)
        }
        numbers = values
    }

    public var description: String { numbers.map(String.init).joined(separator: ".") }

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.numbers.lexicographicallyPrecedes(rhs.numbers)
    }

    static func decodeRelease(_ data: Data) throws -> Self {
        struct Release: Decodable {
            let tag_name: String
            let draft: Bool
            let prerelease: Bool
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard !release.draft, !release.prerelease, release.tag_name.hasPrefix("v"),
              let version = Self(String(release.tag_name.dropFirst())) else {
            throw URLError(.cannotParseResponse)
        }
        return version
    }

    public static func latest() async throws -> Self {
        let url = URL(string: "https://api.github.com/repos/guerrerocarlos/drive-speed/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("DriveSpeed-macOS", forHTTPHeaderField: "User-Agent")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw URLError(.badServerResponse)
        }
        return try decodeRelease(data)
    }
}

public struct HomebrewInstallation: Sendable {
    public static let formula = "guerrerocarlos/tap/drive-speed"
    static let arguments = ["upgrade", formula]
    private static let taps = ["guerrerocarlos/tap", "guerrerocarlos/drive-speed"]
    private let prefix: URL
    private let bundle: URL

    public init?(app: URL) {
        let resolved = app.resolvingSymlinksInPath()
        let root = resolved.deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        guard ["/opt/homebrew", "/usr/local"].contains(root.path),
              FileManager.default.isExecutableFile(atPath: root.appending(path: "bin/brew").path),
              Self.isManaged(resolved, prefix: root) else { return nil }
        prefix = root
        bundle = resolved
    }

    static func isManaged(_ app: URL, prefix: URL) -> Bool {
        let keg = app.deletingLastPathComponent()
        guard app.lastPathComponent == "Drive Speed.app",
              ReleaseVersion(keg.lastPathComponent) != nil,
              keg.deletingLastPathComponent().path == prefix.appending(path: "Cellar/drive-speed").path,
              let data = try? Data(contentsOf: keg.appending(path: "INSTALL_RECEIPT.json")),
              let receipt = try? JSONDecoder().decode(Receipt.self, from: data) else { return false }
        return taps.contains(receipt.source.tap) && receipt.source.spec == "stable"
    }

    public func addToApplications(automatic: Bool) throws -> URL? {
        try ApplicationsShortcut(prefix: prefix, bundle: bundle).install(automatic: automatic)
    }

    private struct Receipt: Decodable {
        struct Source: Decodable { let tap: String; let spec: String }
        let source: Source
    }

    public enum Failure: LocalizedError {
        case command, verification, relaunch
        public var errorDescription: String? {
            switch self {
            case .command: "Homebrew couldn’t complete the upgrade. Run the commands below in Terminal to see its output."
            case .verification: "Couldn’t verify the updated Drive Speed app. Check the Homebrew installation before restarting."
            case .relaunch: "The update is installed. Quit Drive Speed and run drive-speed in Terminal to open it."
            }
        }
    }

    // Read the newly linked bundle directly. Bundle.main still describes the running version.
    static func verifiedCandidate(prefix: URL, minimum: ReleaseVersion) throws -> URL {
        let app = prefix.appending(path: "opt/drive-speed/Drive Speed.app").resolvingSymlinksInPath()
        guard isManaged(app, prefix: prefix),
              let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")),
              let info = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              info["CFBundleIdentifier"] as? String == "local.drivespeed.app",
              info["CFBundleExecutable"] as? String == "DriveSpeed",
              let value = info["CFBundleShortVersionString"] as? String,
              value == app.deletingLastPathComponent().lastPathComponent,
              let version = ReleaseVersion(value), version >= minimum,
              FileManager.default.isExecutableFile(atPath: app.appending(path: "Contents/MacOS/DriveSpeed").path)
        else { throw Failure.verification }
        return app
    }

    /// Blocking operations. Call from a background task only.
    public func upgrade(to minimum: ReleaseVersion) throws -> URL {
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = prefix.path + "/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        environment["GIT_TERMINAL_PROMPT"] = "0"
        environment["HOMEBREW_NO_ASK"] = "1"
        environment["HOMEBREW_NO_INSTALLED_DEPENDENTS_CHECK"] = "1"
        // Keep the running keg available until the replacement has launched.
        environment["HOMEBREW_NO_INSTALL_CLEANUP"] = "1"
        // Another instance or a terminal upgrade may already have installed it.
        if (try? Self.verifiedCandidate(prefix: prefix, minimum: minimum)) == nil {
            // Refresh the tap even if Homebrew's automatic update interval hasn't elapsed.
            let brew = prefix.appending(path: "bin/brew")
            guard try run(brew, ["update"], environment),
                  try run(brew, Self.arguments, environment) else {
                throw Failure.command
            }
        }
        let app = try Self.verifiedCandidate(prefix: prefix, minimum: minimum)
        guard try run(URL(filePath: "/usr/bin/codesign"), ["--verify", "--deep", "--strict", app.path], environment)
        else { throw Failure.verification }
        return app
    }

    private func run(_ executable: URL, _ arguments: [String], _ environment: [String: String]) throws -> Bool {
        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        return process.terminationStatus == 0
    }
}
