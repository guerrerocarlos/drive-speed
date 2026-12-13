import SwiftUI
import DriveSpeedCore

@main
struct DriveSpeedApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    @State private var updater = AppUpdater()
    @State private var model = TestModel()

    var body: some Scene {
        Window("Drive Speed", id: "main") {
            Dashboard(model: model, updater: updater)
                .preferredColorScheme(.dark)
                .task { await addToApplications(automatic: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updater.showCheck() }
                    .disabled(model.running || updater.showing || updater.current.isEmpty)
                if updater.homebrew != nil {
                    Button("Add to Applications") {
                        Task { await addToApplications(automatic: false) }
                    }
                    .disabled(updater.installing)
                }
            }
            CommandGroup(replacing: .newItem) {}
        }
    }

    private func addToApplications(automatic: Bool) async {
        guard let homebrew = updater.homebrew else { return }
        do {
            let link = try await Task.detached(priority: .utility) {
                try homebrew.addToApplications(automatic: automatic)
            }.value
            if !automatic, let link {
                NSWorkspace.shared.activateFileViewerSelecting([link])
            }
        } catch {
            if automatic {
                NSLog("Could not add Drive Speed to Applications: %@", error.localizedDescription)
            } else {
                let alert = NSAlert()
                alert.messageText = "Couldn’t add Drive Speed to Applications"
                alert.informativeText = error.localizedDescription
                alert.runModal()
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

struct Destination: Equatable {
    let url: URL
    let name: String
    let custom: Bool

    static let home = Destination(
        url: FileManager.default.homeDirectoryForCurrentUser,
        name: (try? FileManager.default.homeDirectoryForCurrentUser
            .resourceValues(forKeys: [.volumeNameKey]).volumeName) ?? "Home",
        custom: false
    )

    static func mounted() -> [Destination] {
        let volumes = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: [], options: .skipHiddenVolumes
        ) ?? []
        let homeVolume = try? home.url.resourceValues(forKeys: [.volumeURLKey]).volume
        return [home] + volumes.filter { $0 != homeVolume && $0.path != "/" }.map {
            Destination(url: $0, name: $0.lastPathComponent, custom: false)
        }
    }
}

@MainActor @Observable
final class TestModel {
    var drives = Destination.mounted()
    var destination = Destination.home
    var capacity = ""
    var size = 1_000_000_000
    static let sizes = [64_000_000, 256_000_000, 1_000_000_000, 4_000_000_000, 8_000_000_000]
    var preparedBytes = 0
    var write: SpeedSample?
    var read: SpeedSample?
    var result: BenchmarkResult?
    var error: String?
    var stopped = false
    var stopping = false
    private var worker: Task<BenchmarkResult, Error>?
    private var runID = UUID()
    var running: Bool { worker != nil }
    var disconnected: Bool { !destination.custom && !drives.contains(destination) }

    func reloadDrives() {
        let wasMissing = disconnected
        drives = Destination.mounted()
        if wasMissing && !disconnected {
            if !running { reset() }
            Task { await refreshCapacity() }
        }
    }

    func refreshCapacity() async {
        let url = destination.url
        let detail = await Task.detached(priority: .utility) {
            let info = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey, .volumeIsReadOnlyKey])
            if info?.volumeIsReadOnly == true { return "Read-only volume" }
            guard let bytes = info?.volumeAvailableCapacity else { return "Capacity unavailable" }
            return formatBytes(bytes) + " available"
        }.value
        if url == destination.url { capacity = detail }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = "Select Folder"
        panel.message = "Choose where to create the temporary speed test file."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        destination = Destination(url: url, name: url.lastPathComponent, custom: true)
    }

    func reset() {
        preparedBytes = 0
        write = nil
        read = nil
        result = nil
        stopped = false
        stopping = false
        error = nil
    }

    func toggleTest() {
        if let worker {
            stopping = true
            worker.cancel()
            return
        }
        guard !disconnected else { return }
        reset()
        let id = UUID()
        runID = id
        let url = destination.url
        let bytes = size
        let task = Task.detached(priority: .userInitiated) {
            try Benchmark.run(in: url, bytes: bytes, preparing: { count in
                Task { @MainActor in
                    guard self.runID == id, self.running else { return }
                    self.preparedBytes = count
                }
            }) { sample in
                Task { @MainActor in
                    guard self.runID == id, self.running else { return }
                    if sample.phase == .write { self.write = sample }
                    else { self.read = sample }
                }
            }
        }
        worker = task
        Task {
            do {
                let pair = try await task.value
                stopping = false
                result = pair
                write = pair.write
                read = pair.read
            } catch is CancellationError {
                reset()
                stopped = true
            } catch {
                reset()
                self.error = error.localizedDescription
            }
            worker = nil
            await refreshCapacity()
        }
    }
}

func formatBytes(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}
