import Foundation
import Testing
@testable import DriveSpeedCore

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
}

@Test func measuresBothPhasesAndPreservesFiles() throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let original = folder.appendingPathComponent(".drive-speed.123456")
    try Data([1, 2, 3]).write(to: original)
    var samples: [SpeedSample] = []
    let size = 12_000_123
    let result = try Benchmark.run(in: folder, bytes: size) { samples.append($0) }
    #expect(samples.filter(\.complete).map(\.phase) == [.write, .read])
    for value in [result.write, result.read] {
        #expect(value.bytes == size)
        #expect(value.seconds > 0)
        #expect(value.megabytesPerSecond == Double(size) / 1e6 / value.seconds)
    }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == [original.lastPathComponent])
    #expect(try Data(contentsOf: original) == Data([1, 2, 3]))
}

@Test func fullSizeWritePrecedesFullSizeRead() throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    var writeFinished = false
    let size = 68_000_123
    let result = try Benchmark.run(in: folder, bytes: size) { sample in
        if sample.phase == .write {
            #expect(!writeFinished)
            writeFinished = sample.complete
        } else {
            #expect(writeFinished)
        }
    }
    #expect(result.write.bytes == size)
    #expect(result.read.bytes == size)
    #expect(result.elapsed >= result.write.seconds + result.read.seconds)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func cancellationAfterWriteSkipsRead() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let task = Task.detached {
        try Benchmark.run(in: folder, bytes: 8_000_000) { sample in
            #expect(sample.phase == .write)
            if sample.complete { withUnsafeCurrentTask { $0?.cancel() } }
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func cancellationReleasesFile() async throws {
    let folder = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: folder) }
    let task = Task.detached {
        try Benchmark.run(in: folder, bytes: 8_000_000) { _ in
            withUnsafeCurrentTask { $0?.cancel() }
        }
    }
    await #expect(throws: CancellationError.self) { try await task.value }
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
}

@Test func insufficientCapacity() {
    #expect(throws: BenchmarkError.self) {
        try Benchmark.checkSpace(available: 1_000_000_000, bytes: 1_000_000_000)
    }
}

@Test func missingDirectory() {
    let missing = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    #expect(throws: (any Error).self) {
        try Benchmark.run(in: missing, bytes: 1024) { _ in }
    }
}
