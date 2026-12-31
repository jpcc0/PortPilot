import Darwin
import Foundation

/// Run off the main thread, only for an explicit Thunderbolt inspection.
enum ThunderboltReader {
    enum Failure: LocalizedError {
        case unavailable, timedOut, tooLarge

        var errorDescription: String? {
            switch self {
            case .unavailable: return "Couldn’t read Thunderbolt data from System Information. Try again."
            case .timedOut: return "System Information took too long. Check your connections and try again."
            case .tooLarge: return "The Thunderbolt report exceeded the local size limit."
            }
        }
    }

    static func read() throws -> Data {
        #if TESTING
        LiveAccess.check()
        #endif
        let profiler = Process()
        profiler.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        // Our deadline comes first. The utility can return partial data on its own timeout.
        profiler.arguments = ["-json", "-timeout", "15", "SPThunderboltDataType"]
        profiler.environment = ["LC_ALL": "C", "LANG": "en_US.UTF-8", "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        let output = Pipe()
        profiler.standardOutput = output
        profiler.standardInput = FileHandle.nullDevice
        profiler.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        profiler.terminationHandler = { _ in finished.signal() }
        let deadline = DispatchTime.now() + .seconds(12)
        do { try profiler.run() } catch { throw Failure.unavailable }
        defer {
            try? output.fileHandleForReading.close()
            if profiler.isRunning {
                profiler.terminate()
                if finished.wait(timeout: .now() + .milliseconds(200)) == .timedOut, profiler.isRunning {
                    Darwin.kill(profiler.processIdentifier, SIGKILL)
                }
            }
        }
        let report = try collect(output.fileHandleForReading, deadline: deadline)
        guard finished.wait(timeout: deadline) == .success else { throw Failure.timedOut }
        guard profiler.terminationReason == .exit, profiler.terminationStatus == 0 else { throw Failure.unavailable }
        return report
    }

    /// Drain stdout before waiting for exit. A writer that never closes, even
    /// one inherited by another process, cannot stall all subsequent refreshes.
    static func collect(_ input: FileHandle, deadline: DispatchTime, limit: Int = 4_194_304) throws -> Data {
        let fd = input.fileDescriptor
        let flags = fcntl(fd, F_GETFL)
        guard flags >= 0, fcntl(fd, F_SETFL, flags | O_NONBLOCK) == 0 else { throw Failure.unavailable }
        var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        let chunkSize = 65_536
        var bytes = [UInt8](repeating: 0, count: chunkSize)
        var result = Data()
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            guard now < deadline.uptimeNanoseconds else { throw Failure.timedOut }
            let ms = Int32(clamping: (deadline.uptimeNanoseconds - now) / 1_000_000)
            let ready = Darwin.poll(&descriptor, 1, max(ms, 1))
            if ready == 0 { throw Failure.timedOut }
            if ready < 0 {
                if errno == EINTR { continue }
                throw Failure.unavailable
            }
            let count = Darwin.read(fd, &bytes, chunkSize)
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                throw Failure.unavailable
            }
            if count == 0 {
                guard !result.isEmpty else { throw Failure.unavailable }
                return result
            }
            guard result.count + count <= limit else { throw Failure.tooLarge }
            result.append(contentsOf: bytes.prefix(count))
        }
    }
}
