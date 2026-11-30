import Foundation

/// Runs a child process without blocking the caller's actor and without the
/// pipe-buffer deadlock that occurs when output is read only after exit.
enum ProcessRunner {
    struct Output: Sendable {
        let stdout: Data
        let stderr: Data
        let status: Int32
        var stdoutText: String { String(decoding: stdout, as: UTF8.self) }
        var stderrText: String { String(decoding: stderr, as: UTF8.self) }
    }

    private final class Box: @unchecked Sendable {
        private let lock = NSLock()
        private var data = Data()
        private var flag = false
        func set(_ value: Data) { lock.lock(); data = value; lock.unlock() }
        func get() -> Data { lock.lock(); defer { lock.unlock() }; return data }
        func markTimedOut() { lock.lock(); flag = true; lock.unlock() }
        var timedOut: Bool { lock.lock(); defer { lock.unlock() }; return flag }
    }

    static func run(
        _ executable: URL,
        _ arguments: [String],
        environment: [String: String] = [:],
        timeout: TimeInterval = 60
    ) async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result {
                    try runBlocking(executable, arguments, environment: environment, timeout: timeout)
                })
            }
        }
    }

    private static func runBlocking(
        _ executable: URL, _ arguments: [String], environment: [String: String], timeout: TimeInterval
    ) throws -> Output {
        do {
            let process = Process()
            let out = Pipe()
            let err = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            // Child tools (jamf-cli reads ~/.config) must use the signed-in user's home,
            // even if the app was launched from a shell that carried HOME=/var/root.
            var base = ProcessInfo.processInfo.environment
            if let entry = getpwuid(getuid()), let dir = entry.pointee.pw_dir {
                base["HOME"] = String(cString: dir)
                if let name = entry.pointee.pw_name {
                    base["USER"] = String(cString: name)
                    base["LOGNAME"] = String(cString: name)
                }
            }
            process.environment = base.merging(environment) { _, new in new }
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = out
            process.standardError = err
            try process.run()

            let state = Box()
            let killer = DispatchWorkItem {
                if process.isRunning { state.markTimedOut(); process.terminate() }
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: killer)

            let outBox = Box()
            let errBox = Box()
            let group = DispatchGroup()
            group.enter()
            DispatchQueue.global().async {
                outBox.set(out.fileHandleForReading.readDataToEndOfFile())
                group.leave()
            }
            group.enter()
            DispatchQueue.global().async {
                errBox.set(err.fileHandleForReading.readDataToEndOfFile())
                group.leave()
            }
            group.wait()
            process.waitUntilExit()
            killer.cancel()

            if state.timedOut {
                throw AppFailure.message(
                    "\(executable.lastPathComponent) did not finish within \(Int(timeout)) seconds and was stopped."
                )
            }
            return Output(
                stdout: outBox.get(),
                stderr: errBox.get(),
                status: process.terminationStatus
            )
        }
    }
}
