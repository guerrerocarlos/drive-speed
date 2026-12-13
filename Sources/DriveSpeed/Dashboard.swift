import SwiftUI
import DriveSpeedCore

struct Dashboard: View {
    let model: TestModel
    @Bindable var updater: AppUpdater
    @State private var info = false

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(spacing: 12) {
                driveMenu
                sizeMenu.frame(width: 152)
            }
            .disabled(model.running)
            .padding(.horizontal, 30)
            HStack(spacing: 68) {
                SpeedGauge(writing: false, speed: model.read?.megabytesPerSecond)
                SpeedGauge(writing: true, speed: model.write?.megabytesPerSecond)
            }
            .padding(.top, 37)
            action
            status
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .frame(height: 36)
                .padding(.bottom, 11)
        }
        .frame(width: 640)
        .background(LinearGradient(colors: [Color(red: 0.12, green: 0.13, blue: 0.16),
                                             Color(red: 0.068, green: 0.074, blue: 0.093)],
                                   startPoint: .top, endPoint: .bottom))
        .padding(.top, -32)
        .sheet(isPresented: $updater.showing, onDismiss: updater.sheetDismissed) {
            UpdateSheet(updater: updater, testing: model.running)
        }
        .task {
            while !Task.isCancelled {
                if !model.running && !updater.showing { await updater.check() }
                do { try await Task.sleep(for: .seconds(3600)) } catch { break }
            }
        }
        .task(id: model.destination) {
            model.capacity = ""
            model.reset()
            await model.refreshCapacity()
        }
        .onChange(of: model.size) { model.reset() }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didMountNotification)) { _ in
            model.reloadDrives()
        }
        .onReceive(NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didUnmountNotification)) { _ in
            model.reloadDrives()
        }
        .alert("Couldn’t complete the test", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } }
        )) { Button("OK") { model.error = nil } } message: { Text(model.error ?? "") }
    }

    private var header: some View {
        Text("Drive Speed")
            .font(.system(size: 14, weight: .semibold))
            .frame(maxWidth: .infinity)
            .overlay(alignment: .trailing) {
                HStack(spacing: 12) {
                    if let version = updater.available {
                        Button { updater.showing = true } label: {
                            Label("New Version \(version.description)", systemImage: "arrow.down.circle.fill")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 10)
                                .frame(height: 24)
                                .background(Color.blue.gradient, in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .focusEffectDisabled()
                        .disabled(model.running)
                        .help(model.running ? "Finish the speed test to update" : "View update details")
                    }
                    if !updater.current.isEmpty {
                        Text("v\(updater.current)")
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .accessibilityLabel("Installed version \(updater.current)")
                    }
                    infoButton
                }
                .padding(.trailing, 20)
            }
            .frame(height: 36)
            .padding(.bottom, 14)
    }

    private var infoButton: some View {
        Button { info.toggle() } label: {
            Image(systemName: "info.circle").font(.system(size: 16))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .focusEffectDisabled()
        .accessibilityLabel("About the speed test")
        .popover(isPresented: $info, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Sequential speed test").font(.headline)
                Text("Drive Speed prepares a 64 MB temporary file, measures read speed, then measures writes at the selected size. Preparation is excluded from both speeds. The file is removed automatically.")
                Text("Both gauges run from 0 to 4,000 MB/s. The numbers show the full average speed even above 4,000 MB/s. Drive and network caches can affect speeds.")
                Text("Choose a larger write size for a longer sample.").foregroundStyle(.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 272)
            .padding(18)
        }
    }

    private var driveMenu: some View {
        Menu {
            ForEach(model.drives, id: \.url) { drive in
                Button { model.destination = drive } label: {
                    if model.destination == drive { Label(drive.name, systemImage: "checkmark") }
                    else { Text(drive.name) }
                }
            }
            Divider()
            Button("Choose Folder…", systemImage: "folder") { model.chooseFolder() }
        } label: {
            HStack(spacing: 13) {
                Image(systemName: model.destination.custom ? "folder.fill" : "externaldrive.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 27))
                    .foregroundStyle(Color(white: 0.86))
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.destination.name).font(.system(size: 15, weight: .semibold))
                    Text(model.disconnected ? "Disconnected" : model.capacity).foregroundStyle(.secondary).font(.system(size: 12))
                }
                .lineLimit(1)
                .truncationMode(.middle)
            }
            .pickerLabel()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Drive or folder")
        .accessibilityValue(model.destination.name)
        .help(model.destination.url.path)
    }

    private var sizeMenu: some View {
        Menu {
            ForEach(TestModel.sizes, id: \.self) { size in
                Button { model.size = size } label: {
                    if model.size == size { Label(formatBytes(size), systemImage: "checkmark") }
                    else { Text(formatBytes(size)) }
                }
            }
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text("Write size").foregroundStyle(.secondary).font(.system(size: 12))
                Text(formatBytes(model.size)).font(.system(size: 15, weight: .semibold))
            }
            .pickerLabel()
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Write size")
        .accessibilityValue(formatBytes(model.size))
    }

    private var action: some View {
        Button(action: model.toggleTest) {
            Label(model.running ? "Stop Test" : "Start Test",
                  systemImage: model.running ? "stop.fill" : "play.fill")
                .font(.system(size: 16, weight: .semibold))
                .frame(width: 184, height: 44)
                .foregroundStyle(.white)
                .background((model.running ? Color.red : Color.blue).gradient, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.13)))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(.space, modifiers: [])
        .disabled(updater.showing || model.stopping || (model.disconnected && !model.running))
    }

    @ViewBuilder private var status: some View {
        if model.stopping {
            Text("Stopping…")
        } else if model.running {
            let readSize = Benchmark.readSize(for: model.size)
            Group {
                if model.read?.complete == true {
                    Text("Writing \(formatBytes(model.write?.bytes ?? 0)) of \(formatBytes(model.size))")
                } else if model.preparedBytes < readSize && model.read == nil {
                    Text("Preparing read test · \(formatBytes(model.preparedBytes)) of \(formatBytes(readSize))")
                } else {
                    Text("Reading \(formatBytes(model.read?.bytes ?? 0)) of \(formatBytes(readSize))")
                }
            }
            .monospacedDigit()
        } else if let result = model.result {
            if result.cacheBypass {
                HStack(spacing: 5) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                    Text("Test complete in \(result.elapsed, specifier: "%.2f") s")
                }
            } else {
                Label("Test complete. Caching may increase reported speeds.", systemImage: "exclamationmark.triangle")
            }
        } else if model.stopped {
            Text("Test stopped")
        } else {
            Text("Reads 64 MB, then writes \(formatBytes(model.size))")
        }
    }
}

private extension View {
    func pickerLabel() -> some View {
        HStack {
            self
            Spacer(minLength: 8)
            Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 17)
        .frame(height: 62)
        .background(.white.opacity(0.055), in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.10)))
        .contentShape(Rectangle())
    }
}
