import Foundation
import Darwin

public struct SpeedSample: Sendable {
    public enum Phase: Sendable { case write, read }

    public let phase: Phase
    public let bytes: Int
    public let seconds: Double
    public let complete: Bool

    public var megabytesPerSecond: Double {
        Double(bytes) / 1_000_000 / seconds
    }
}

public struct BenchmarkResult: Sendable {
    public let write: SpeedSample
    public let read: SpeedSample
    public let cacheBypass: Bool
    public let elapsed: Double
}

public enum BenchmarkError: LocalizedError {
    case insufficientSpace
    case readOnly
    case incomplete
    case cleanup(String)
    case system(String, Int32)

    public var errorDescription: String? {
        switch self {
        case .insufficientSpace: "Not enough free space. Choose a smaller test or a different drive."
        case .readOnly: "This volume is read-only. Choose a writable volume."
        case let .cleanup(path): "Couldn’t remove the temporary file at \(path). Check the drive and remove the file manually."
        case .incomplete: "The test file ended unexpectedly."
        case let .system(operation, code):
            "\(operation) failed. \(String(cString: strerror(code)))."
        }
    }
}

public enum Benchmark {
    public static func readSize(for bytes: Int) -> Int { min(bytes, 64_000_000) }

    static func checkSpace(available: Int?, bytes: Int) throws {
        // Leave some headroom even on small removable drives.
        if let available, available < bytes + 32_000_000 {
            throw BenchmarkError.insufficientSpace
        }
    }

    /// Blocking I/O. Run on a background task and deliver only occasional UI updates.
    public static func run(in directory: URL, bytes: Int,
                           preparing: (Int) -> Void = { _ in },
                           progress: (SpeedSample) -> Void) throws -> BenchmarkResult {
        precondition(bytes > 0)
        try Task.checkCancellation()
        let volume = try directory.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeAvailableCapacityKey])
        if volume.volumeIsReadOnly == true { throw BenchmarkError.readOnly }
        try checkSpace(available: volume.volumeAvailableCapacity, bytes: bytes)

        let blockSize = min(bytes, 4 * 1024 * 1024)
        let buffer = UnsafeMutableRawPointer.allocate(byteCount: blockSize, alignment: Int(getpagesize()))
        defer { buffer.deallocate() }
        arc4random_buf(buffer, blockSize)

        let path = directory.appendingPathComponent(".drive-speed.XXXXXX").path
        let name = FileManager.default.fileSystemRepresentation(withPath: path)
        var template = Array(UnsafeBufferPointer(start: name, count: strlen(name) + 1))
        let fd = mkstemp(&template)
        guard fd >= 0 else { throw BenchmarkError.system("Creating a test file", errno) }
        // Remove the directory entry immediately so closing the descriptor also
        // frees the data on cancellation, forced quit, or a normal exit.
        let unlinked = unlink(template) == 0
        let result = Result {
            try measure(fd: fd, buffer: buffer, blockSize: blockSize, bytes: bytes,
                        preparing: preparing, progress: progress)
        }
        let closeError = close(fd) == 0 ? nil : errno
        // Some shares only allow deletion after the last handle closes.
        if !unlinked && unlink(template) != 0 && errno != ENOENT {
            throw BenchmarkError.cleanup(template.withUnsafeBufferPointer { String(cString: $0.baseAddress!) })
        }
        let pair = try result.get()
        if let closeError { throw BenchmarkError.system("Closing the test file", closeError) }
        return pair
    }

    private static func measure(fd: Int32, buffer: UnsafeMutableRawPointer, blockSize: Int,
                                bytes: Int, preparing: (Int) -> Void,
                                progress: (SpeedSample) -> Void) throws -> BenchmarkResult {
        let cacheBypass = fcntl(fd, F_NOCACHE, 1) == 0
        let start = DispatchTime.now().uptimeNanoseconds
        let readBytes = readSize(for: bytes)
        // Use real, flushed data on the selected volume. Preparation never feeds a gauge.
        _ = try transfer(.write, fd: fd, buffer: buffer, blockSize: blockSize, bytes: readBytes) {
            preparing($0.bytes)
        }
        try Task.checkCancellation()
        guard lseek(fd, 0, SEEK_SET) == 0 else { throw BenchmarkError.system("Rewinding", errno) }
        let read = try transfer(.read, fd: fd, buffer: buffer, blockSize: blockSize,
                                bytes: readBytes, progress: progress)
        try Task.checkCancellation()
        guard ftruncate(fd, 0) == 0, lseek(fd, 0, SEEK_SET) == 0 else {
            throw BenchmarkError.system("Resetting the test file", errno)
        }
        arc4random_buf(buffer, blockSize)
        let write = try transfer(.write, fd: fd, buffer: buffer, blockSize: blockSize,
                                 bytes: bytes, progress: progress)
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e9
        return BenchmarkResult(write: write, read: read, cacheBypass: cacheBypass, elapsed: elapsed)
    }

    private static func transfer(_ phase: SpeedSample.Phase, fd: Int32, buffer: UnsafeMutableRawPointer,
                                 blockSize: Int, bytes: Int, progress: (SpeedSample) -> Void) throws -> SpeedSample {
        var transferred = 0
        let start = DispatchTime.now().uptimeNanoseconds
        var lastUpdate = start

        func report(_ now: UInt64, complete: Bool) -> SpeedSample {
            let elapsed = Double(max(1, now - start)) / 1_000_000_000
            let sample = SpeedSample(phase: phase, bytes: transferred, seconds: elapsed, complete: complete)
            progress(sample)
            return sample
        }

        while transferred < bytes {
            try Task.checkCancellation()
            let count = min(blockSize, bytes - transferred)
            let n: Int
            switch phase {
            case .write:
                // Vary each page across passes without timing random number generation.
                for offset in stride(from: 0, to: count - 7, by: 4096) {
                    buffer.storeBytes(of: transferred + offset, toByteOffset: offset, as: Int.self)
                }
                n = Darwin.write(fd, buffer, count)
            case .read:
                n = Darwin.read(fd, buffer, count)
            }
            if n < 0 {
                if errno == EINTR { continue }
                throw BenchmarkError.system(phase == .write ? "Writing" : "Reading", errno)
            }
            guard n > 0 else { throw BenchmarkError.incomplete }
            transferred += n
            let now = DispatchTime.now().uptimeNanoseconds
            if now - lastUpdate >= 60_000_000 && transferred < bytes {
                _ = report(now, complete: false)
                lastUpdate = now
            }
        }
        // Include the flush in the final write rate. Some volumes only support fsync.
        if phase == .write && fcntl(fd, F_FULLFSYNC) != 0 {
            let code = errno
            guard [ENOTSUP, ENOTTY, EINVAL, ENOSYS, EOPNOTSUPP].contains(code) else {
                throw BenchmarkError.system("Flushing writes", code)
            }
            if fsync(fd) != 0 { throw BenchmarkError.system("Flushing writes", errno) }
        }
        try Task.checkCancellation()
        return report(DispatchTime.now().uptimeNanoseconds, complete: true)
    }
}
