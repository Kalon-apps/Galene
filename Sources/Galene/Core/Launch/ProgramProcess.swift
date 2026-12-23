// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Darwin
import Foundation
import Synchronization

struct ProgramFailure: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? {
        message
    }
}

struct ProgramRequest: Sendable {
    let executable: String
    let arguments: [String]
    let directory: String
    let environment: [String: String]
}

final class CaptureExpiry: Sendable {
    private let state = Mutex<(fired: Bool, expire: (@Sendable () -> Void)?)>((false, nil))

    func fire() {
        let expire = state.withLock { state in
            state.fired = true
            return state.expire.take()
        }
        expire?()
    }

    func registerIfPending(_ expire: @escaping @Sendable () -> Void) -> Bool {
        state.withLock { state in
            guard !state.fired else { return false }
            state.expire = expire
            return true
        }
    }
}

enum ProgramProcess {
    static let outputReadChunkSize = 8_192
    static let outputReadsPerEvent = 32

    static func configure(_ process: Process, for request: borrowing ProgramRequest) {
        process.executableURL = URL(fileURLWithPath: request.executable)
        process.arguments = request.arguments
        process.environment = request.environment
        process.currentDirectoryURL = URL(fileURLWithPath: request.directory)
    }

    static func makeNonblocking(_ descriptor: Int32) -> Bool {
        fcntl(descriptor, F_SETFL, O_NONBLOCK) != -1
    }

    static func killDirectChild(_ pid: pid_t) -> Bool {
        pid > 0 && (kill(pid, SIGKILL) == 0 || errno == ESRCH)
    }

    @concurrent
    static func start(_ argv: [String], environment: [String: String]? = nil) async throws {
        let request = try resolve(argv, environment: environment)
        try Task.checkCancellation()
        try await withCheckedThrowingContinuation { (started: CheckedContinuation<Void, Error>) in
            do {
                try DetachedProgram(request: request).start(started)
            } catch {
                started.resume(throwing: error)
            }
        }
    }

    static func resolve(
        _ argv: [String],
        environment: [String: String]? = nil
    ) throws(ProgramFailure) -> ProgramRequest {
        let environment = environment ?? ProcessInfo.processInfo.environment
        let directory = FileManager.default.currentDirectoryPath
        guard let program = argv.first, !program.isEmpty else { throw ProgramFailure("Missing executable.") }
        let executable: String
        if program.hasPrefix("/") {
            executable = program
        } else {
            guard !program.contains("/"), let path = environment["PATH"] else {
                throw ProgramFailure("No executable for '\(program)' on Galene's PATH.")
            }
            let workingDirectory = URL(fileURLWithPath: directory, isDirectory: true)
            let folders = path.components(separatedBy: ":")
            guard let match = folders.lazy.map({ folder in
                let base = folder.isEmpty ? workingDirectory : URL(
                    fileURLWithPath: folder,
                    relativeTo: workingDirectory
                )
                return base.appendingPathComponent(program).standardizedFileURL.path
            }).first(where: { candidate in
                var isDirectory: ObjCBool = false
                return FileManager.default.fileExists(atPath: candidate, isDirectory: &isDirectory)
                    && !isDirectory.boolValue && FileManager.default.isExecutableFile(atPath: candidate)
            }) else { throw ProgramFailure("No executable for '\(program)' on Galene's PATH.") }
            executable = match
        }
        return ProgramRequest(
            executable: executable, arguments: Array(argv.dropFirst()), directory: directory, environment: environment
        )
    }
}

private final class DetachedProgram: Sendable {
    private let finished = Mutex(false)
    private let process = Process()
    private let pipe = Pipe()
    private let queue = DispatchQueue(label: "com.omniwm.program.process", qos: .userInitiated)
    private let reader: DispatchSourceRead
    private let descriptor: Int32

    init(request: ProgramRequest) throws(ProgramFailure) {
        descriptor = pipe.fileHandleForReading.fileDescriptor
        guard ProgramProcess.makeNonblocking(descriptor) else {
            throw ProgramFailure("The command output pipe could not be configured.")
        }
        reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: queue)
        ProgramProcess.configure(process, for: request)
    }

    func start(_ started: CheckedContinuation<Void, Error>) {
        queue.async { [self] in
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = pipe
            process.standardError = pipe
            reader.setEventHandler { self.drain() }
            reader.setCancelHandler { [pipe] in try? pipe.fileHandleForReading.close() }
            process.terminationHandler = { _ in
                self.queue.async { self.finish() }
            }
            reader.resume()
            do {
                try process.run()
            } catch {
                try? pipe.fileHandleForWriting.close()
                finish()
                started.resume(throwing: error)
                return
            }
            started.resume()
            do {
                try pipe.fileHandleForWriting.close()
            } catch {
                finish()
            }
        }
    }

    private func drain() {
        guard !reader.isCancelled else { return }
        var buffer = [UInt8](repeating: 0, count: ProgramProcess.outputReadChunkSize)
        for _ in 0 ..< ProgramProcess.outputReadsPerEvent {
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, $0.count) }
            if count == 0 {
                reader.cancel()
                return
            }
            if count < 0, errno != EINTR { return }
        }
    }

    private func finish() {
        let alreadyFinished = finished.withLock { finished in
            defer { finished = true }
            return finished
        }
        guard !alreadyFinished else { return }
        drain()
        reader.setEventHandler(handler: nil)
        reader.cancel()
        process.terminationHandler = nil
    }
}
