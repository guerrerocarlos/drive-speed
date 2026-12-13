import Darwin
import Foundation

/// Only used for a stable Homebrew installation. Keep the link pointed at opt
/// so replacing the versioned keg does not require touching Applications again.
struct ApplicationsShortcut {
    let prefix: URL
    let bundle: URL

    func install(automatic: Bool,
                 system: URL = URL(filePath: "/Applications"),
                 personal: URL = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
                 defaults: UserDefaults = .standard) throws -> URL? {
        let key = "HomebrewApplicationsShortcutCreated"
        let fm = FileManager.default
        // An existing shortcut cask may have a custom --appdir. Leave it in charge.
        if automatic && (defaults.bool(forKey: key) ||
            fm.fileExists(atPath: prefix.appending(path: "Caskroom/drive-speed-app").path)) {
            return nil
        }

        let target = prefix.appending(path: "opt/drive-speed/Drive Speed.app")
        guard target.resolvingSymlinksInPath().path == bundle.path,
              fm.fileExists(atPath: bundle.path) else {
            throw HomebrewInstallation.Failure.verification
        }
        let shared = system.appending(path: "Drive Speed.app")
        let local = personal.appending(path: "Drive Speed.app")
        for link in [shared, local] {
            if (try? fm.destinationOfSymbolicLink(atPath: link.path)) == target.path {
                defaults.set(true, forKey: key)
                return link
            }
        }

        // symlink is atomic and never replaces an existing app, file or dangling link.
        func create(_ link: URL) throws -> URL {
            guard symlink(target.path, link.path) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            defaults.set(true, forKey: key)
            return link
        }

        do {
            return try create(shared)
        } catch let error as POSIXError where [.EACCES, .EPERM, .EROFS].contains(error.code) {
            try fm.createDirectory(at: personal, withIntermediateDirectories: true)
            return try create(local)
        }
    }
}
