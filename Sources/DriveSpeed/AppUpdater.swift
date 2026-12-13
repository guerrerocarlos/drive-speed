import SwiftUI
import DriveSpeedCore

@MainActor @Observable
final class AppUpdater {
    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    let homebrew = HomebrewInstallation(app: Bundle.main.bundleURL)
    var showing = false
    private(set) var available: ReleaseVersion?
    private(set) var checking = false
    private(set) var installing = false
    private(set) var error: String?
    private var replacementLaunched = false

    func check() async {
        guard !checking, !installing, let installed = ReleaseVersion(current) else { return }
        checking = true
        error = nil
        defer { checking = false }
        do {
            let latest = try await ReleaseVersion.latest()
            available = latest > installed ? latest : nil
        } catch {
            // A background check never opens a dialog or clears a known update.
            self.error = "Couldn’t check GitHub for updates. Try again when you’re online."
        }
    }

    func showCheck() {
        showing = true
        Task { await check() }
    }

    func sheetDismissed() {
        // SwiftUI prevents termination while the progress sheet disallows dismissal.
        if replacementLaunched { NSApp.terminate(nil) }
    }

    func install() {
        guard let homebrew, let available, !checking, !installing else { return }
        installing = true
        error = nil
        Task {
            do {
                let app = try await Task.detached(priority: .utility) {
                    try homebrew.upgrade(to: available)
                }.value
                let config = NSWorkspace.OpenConfiguration()
                config.createsNewApplicationInstance = true
                let launched = try await NSWorkspace.shared.openApplication(at: app, configuration: config)
                guard launched.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      launched.bundleURL?.resolvingSymlinksInPath().path == app.path else {
                    throw HomebrewInstallation.Failure.relaunch
                }
                for _ in 0..<100 {
                    if launched.isFinishedLaunching || launched.isTerminated { break }
                    try await Task.sleep(for: .milliseconds(100))
                }
                guard launched.isFinishedLaunching, !launched.isTerminated else {
                    throw HomebrewInstallation.Failure.relaunch
                }
                replacementLaunched = true
                installing = false
                showing = false
            } catch {
                self.error = error.localizedDescription
                installing = false
            }
        }
    }
}

struct UpdateSheet: View {
    let updater: AppUpdater
    let testing: Bool
    @State private var copied = false
    @FocusState private var releaseFocused: Bool

    private var title: String {
        if updater.installing { return "Updating Drive Speed…" }
        if updater.checking { return "Checking for updates…" }
        if let version = updater.available { return "New Version \(version)" }
        return updater.error == nil ? "You’re up to date" : "Update check failed"
    }

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable().frame(width: 68, height: 68)
            VStack(spacing: 5) {
                Text(title).font(.title2.bold())
                Text("Installed version \(updater.current)").foregroundStyle(.secondary)
            }
            if updater.installing || updater.checking {
                ProgressView().progressViewStyle(.linear)
                if updater.installing {
                    Text("Homebrew is downloading and verifying the update. Drive Speed will reopen when it’s ready.")
                }
            } else {
                if let error = updater.error { Text(error).foregroundStyle(.orange) }
                if updater.available != nil {
                    if updater.homebrew == nil {
                        Text("This copy is outside Homebrew. Quit Drive Speed, then run these commands in Terminal to install and open the Homebrew copy.")
                    } else if updater.error == nil {
                        Text("Homebrew will download the latest Apple Silicon release, verify its checksum, and install it. Drive Speed will then reopen.")
                    }
                }
                if updater.available != nil || updater.error != nil {
                    if let text = manualCommands { commands(text) }
                    HStack(spacing: 16) {
                        if let text = manualCommands {
                            Button(copied ? "Copied" : "Copy Commands") {
                                NSPasteboard.general.clearContents()
                                copied = NSPasteboard.general.setString(text, forType: .string)
                            }
                        }
                        Link("View release on GitHub ↗", destination: URL(string: "https://github.com/guerrerocarlos/drive-speed/releases/latest")!)
                            .focused($releaseFocused)
                            .task {
                                // Clear the sheet's automatic focus once, preserving later Tab navigation.
                                await Task.yield()
                                releaseFocused = false
                            }
                    }
                }
            }
            if !updater.installing {
                HStack(spacing: 12) {
                    Button("Close") { updater.showing = false }.keyboardShortcut(.cancelAction)
                    if !updater.checking {
                        if updater.available != nil && updater.homebrew != nil {
                            Button("Install & Relaunch") { updater.install() }
                                .keyboardShortcut(.defaultAction)
                                .disabled(testing)
                        } else if updater.error != nil {
                            Button("Try Again") { updater.showCheck() }.keyboardShortcut(.defaultAction)
                        }
                    }
                }
                .controlSize(.large)
            }
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 390)
        .padding(26)
        .interactiveDismissDisabled(updater.installing)
    }

    private var manualCommands: String? {
        guard updater.available != nil else { return nil }
        if updater.homebrew == nil {
            return "brew tap guerrerocarlos/drive-speed https://github.com/guerrerocarlos/drive-speed.git\nbrew install guerrerocarlos/drive-speed/drive-speed guerrerocarlos/drive-speed/drive-speed-app\ndrive-speed"
        }
        return updater.error == nil ? nil : "brew update\nbrew upgrade \(HomebrewInstallation.formula)"
    }

    private func commands(_ text: String) -> some View {
        Text(verbatim: text)
            .font(.system(size: 11, design: .monospaced))
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}
