// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Darwin
import Dispatch
import Foundation
import Synchronization

struct ProgramCaptureResult: Sendable {
    enum Status: String, Sendable {
        case exited
        case signaled
        case launchFailed = "launch-failed"
        case ioFailed = "io-failed"
        case timedOut = "timed-out"
    }

    let status: Status
    var code: Int32?
    var signal: Int32?
    var stdout = Data()
    var stderr = Data()
    var stdoutTruncated = false
    var stderrTruncated = false
    var error: String?
}

extension ProgramProcess {
    static let captureDeadline: TimeInterval = 30
    static let captureStreamLimit = 65_536

    @concurrent
    static func capture(
        _ argv: [String],
        expiry: CaptureExpiry? = nil,
        deadline: DispatchTime = .now() + ProgramProcess.captureDeadline,
        onCancellation: (@Sendable () -> Void)? = nil,
        onResult: @escaping @Sendable (ProgramCaptureResult) -> Void
    ) async -> Bool {
        guard !Task.isCancelled else { return false }
        let request: ProgramRequest
        do {
            request = try resolve(argv)
        } catch {
            guard !Task.isCancelled else { return false }
            onResult(ProgramCaptureResult(status: .launchFailed, error: error.localizedDescription))
            return true
        }
        let operation: ProgramCaptureOperation
        do {
            operation = try ProgramCaptureOperation(
                request: request,
                onCancellation: onCancellation,
                onResult: onResult
            )
        } catch {
            guard !Task.isCancelled else { return false }
            onResult(ProgramCaptureResult(status: .ioFailed, error: error.localizedDescription))
            return true
        }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                operation.start(expiry: expiry, deadline: deadline, continuation: continuation)
            }
        } onCancel: {
            operation.cancel()
        }
    }
}

private enum ProgramCaptureStream {
    case stdout, stderr
}

private struct ProgramCapturePipe: Sendable {
    let reading: FileHandle
    let writing: FileHandle
    let descriptor: Int32

    init() throws(ProgramFailure) {
        let descriptors = withUnsafeTemporaryAllocation(of: Int32.self, capacity: 2) { buffer -> (Int32, Int32)? in
            guard Darwin.pipe(buffer.baseAddress!) == 0 else { return nil }
            return (buffer[0], buffer[1])
        }
        guard let (readFD, writeFD) = descriptors else {
            throw ProgramFailure("The command output pipe could not be opened.")
        }
        guard fcntl(readFD, F_SETFD, FD_CLOEXEC) == 0,
              fcntl(writeFD, F_SETFD, FD_CLOEXEC) == 0,
              ProgramProcess.makeNonblocking(readFD)
        else {
            close(readFD)
            close(writeFD)
            throw ProgramFailure("The command output pipe could not be configured.")
        }
        reading = FileHandle(fileDescriptor: readFD, closeOnDealloc: true)
        writing = FileHandle(fileDescriptor: writeFD, closeOnDealloc: true)
        descriptor = readFD
    }
}

private struct ProgramCaptureBuffer: ~Copyable {
    enum Drain {
        case pending, end, failed
    }

    static let chunkSize = ProgramProcess.outputReadChunkSize
    private static let finalReads = ProgramProcess.captureStreamLimit / chunkSize + 1

    private var bytes: UnsafeMutableRawPointer?
    private var byteCount = 0
    private var truncated = false
    private var reachedEOF = false

    init() throws(ProgramFailure) {
        guard let bytes = malloc(ProgramProcess.captureStreamLimit) else {
            throw ProgramFailure("The command output buffer could not be allocated.")
        }
        self.bytes = bytes
    }

    deinit { free(bytes) }

    mutating func drain(_ descriptor: Int32, scratch: UnsafeMutableRawPointer, final: Bool) -> Drain {
        guard !reachedEOF, let bytes else { return .end }
        for _ in 0 ..< (final ? Self.finalReads : ProgramProcess.outputReadsPerEvent) {
            let room = ProgramProcess.captureStreamLimit - byteCount
            let destination = room == 0 ? scratch : bytes + byteCount
            let limit = room == 0 ? Self.chunkSize : min(room, Self.chunkSize)
            let received = read(descriptor, destination, limit)
            if received > 0 {
                if room == 0 {
                    truncated = true
                    if final { return .pending }
                } else {
                    byteCount += received
                }
            } else if received == 0 {
                reachedEOF = true
                return .end
            } else {
                switch errno {
                case EINTR: continue
                case EAGAIN,
                     EWOULDBLOCK: return .pending
                default: return .failed
                }
            }
        }
        return .pending
    }

    mutating func take() -> (Data, Bool) {
        let incomplete = truncated || !reachedEOF
        guard let bytes = bytes.take() else { return (Data(), incomplete) }
        guard byteCount > 0 else {
            free(bytes)
            return (Data(), incomplete)
        }
        return (Data(bytesNoCopy: bytes, count: byteCount, deallocator: .free), incomplete)
    }

    mutating func discard() {
        free(bytes.take())
    }
}

private final class ProgramCaptureOperation: Sendable {
    typealias Receiver = @Sendable (ProgramCaptureResult) -> Void
    typealias Cancellation = @Sendable () -> Void

    private struct State: ~Copyable {
        var stdout: ProgramCaptureBuffer
        var stderr: ProgramCaptureBuffer
        let scratch: UnsafeMutableRawPointer
        var receive: Receiver?
        var onCancellation: Cancellation?
        var continuation: CheckedContinuation<Bool, Never>?
        var submitted = false

        static func allocate(
            receive: @escaping Receiver,
            onCancellation: Cancellation?
        ) throws(ProgramFailure) -> Self {
            let stdout = try ProgramCaptureBuffer()
            let stderr = try ProgramCaptureBuffer()
            guard let scratch = malloc(ProgramCaptureBuffer.chunkSize) else {
                throw ProgramFailure("The command output buffer could not be allocated.")
            }
            return Self(
                stdout: consume stdout, stderr: consume stderr, scratch: scratch,
                receive: receive, onCancellation: onCancellation
            )
        }

        private init(
            stdout: consuming ProgramCaptureBuffer, stderr: consuming ProgramCaptureBuffer,
            scratch: UnsafeMutableRawPointer, receive: @escaping Receiver, onCancellation: Cancellation?
        ) {
            self.stdout = consume stdout
            self.stderr = consume stderr
            self.scratch = scratch
            self.receive = receive
            self.onCancellation = onCancellation
        }

        deinit { free(scratch) }
    }

    private let process = Process()
    private let queue = DispatchQueue(label: "dev.galene.program.capture", qos: .userInitiated)
    private let state: Mutex<State>
    private let stdout: ProgramCapturePipe
    private let stderr: ProgramCapturePipe
    private let stdoutReader: DispatchSourceRead
    private let stderrReader: DispatchSourceRead
    private let timer: DispatchSourceTimer

    init(
        request: ProgramRequest, onCancellation: Cancellation?, onResult: @escaping Receiver
    ) throws(ProgramFailure) {
        state = Mutex(try State.allocate(receive: onResult, onCancellation: onCancellation))
        stdout = try ProgramCapturePipe()
        stderr = try ProgramCapturePipe()
        stdoutReader = DispatchSource.makeReadSource(fileDescriptor: stdout.descriptor, queue: queue)
        stderrReader = DispatchSource.makeReadSource(fileDescriptor: stderr.descriptor, queue: queue)
        timer = DispatchSource.makeTimerSource(queue: queue)
        ProgramProcess.configure(process, for: request)
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = stdout.writing
        process.standardError = stderr.writing
    }

    func start(
        expiry: CaptureExpiry?, deadline: DispatchTime, continuation: CheckedContinuation<Bool, Never>
    ) {
        queue.async { [self] in
            let wantsResult = state.withLock { state in
                state.continuation = continuation
                return state.receive != nil
            }
            beginSources(deadline: deadline)
            guard wantsResult else {
                _ = closeWriters()
                closeCapture()
                finishLifetime()
                return
            }
            guard deadline > .now(), expiry?.registerIfPending({ [weak self] in self?.requestExpiry() }) != false else {
                endBeforeLaunch(.timedOut, error: "The command exceeded its output capture deadline.")
                return
            }
            do {
                try process.run()
            } catch {
                endBeforeLaunch(.launchFailed, error: error.localizedDescription)
                return
            }
            if !closeWriters() {
                failIO("The command output pipe could not be closed.")
            }
        }
    }

    private func beginSources(deadline: DispatchTime) {
        stdoutReader.setEventHandler { [self, descriptor = stdout.descriptor] in
            observe(.stdout, descriptor: descriptor)
        }
        stderrReader.setEventHandler { [self, descriptor = stderr.descriptor] in
            observe(.stderr, descriptor: descriptor)
        }
        stdoutReader.setCancelHandler { [handle = stdout.reading] in try? handle.close() }
        stderrReader.setCancelHandler { [handle = stderr.reading] in try? handle.close() }
        timer.setEventHandler { [self] in expire() }
        timer.schedule(deadline: deadline)
        process.terminationHandler = { [self] child in
            let status = child.terminationStatus
            let signaled = child.terminationReason == .uncaughtSignal
            queue.async { [self] in childExited(status, signaled: signaled) }
        }
        stdoutReader.activate()
        stderrReader.activate()
        timer.activate()
    }

    func cancel() {
        queue.async { [self] in
            let (needsClose, acknowledge) = state.withLock { state in
                let needsClose = state.continuation != nil && state.receive != nil
                state.receive = nil
                state.stdout.discard()
                state.stderr.discard()
                return (needsClose, state.onCancellation.take())
            }
            if needsClose { closeCapture() }
            _ = stopChild()
            acknowledge?()
        }
    }

    private func requestExpiry() {
        queue.async { [self] in expire() }
    }

    private func expire() {
        guard process.isRunning, state.withLock({ $0.receive != nil }) else { return }
        let stopped = stopChild()
        publish(
            .timedOut,
            error: stopped
                ? "The command exceeded its output capture deadline."
                : "The timed-out command could not be stopped.",
            includesCapture: true
        )
    }

    private func observe(_ stream: ProgramCaptureStream, descriptor: Int32) {
        switch drain(stream, descriptor: descriptor, final: false) {
        case .end:
            (stream == .stdout ? stdoutReader : stderrReader).cancel()
        case .failed:
            failIO("The command output could not be read.")
        case .pending:
            break
        }
    }

    private func drain(_ stream: ProgramCaptureStream, descriptor: Int32, final: Bool) -> ProgramCaptureBuffer.Drain {
        return state.withLock { state in
            guard state.receive != nil else { return .end }
            let scratch = state.scratch
            switch stream {
            case .stdout: return state.stdout.drain(descriptor, scratch: scratch, final: final)
            case .stderr: return state.stderr.drain(descriptor, scratch: scratch, final: final)
            }
        }
    }

    private func childExited(_ status: Int32, signaled: Bool) {
        let output = drain(.stdout, descriptor: stdout.descriptor, final: true)
        let errors = drain(.stderr, descriptor: stderr.descriptor, final: true)
        if output == .failed || errors == .failed {
            publish(.ioFailed, error: "The command output could not be read.", includesCapture: true)
        } else {
            publish(signaled ? .signaled : .exited, number: status, includesCapture: true)
        }
        finishLifetime()
    }

    private func failIO(_ message: String) {
        let stopped = stopChild()
        let error = stopped ? message : "\(message) The command could not be stopped."
        publish(.ioFailed, error: error, includesCapture: true)
    }

    private func stopChild() -> Bool {
        !process.isRunning || ProgramProcess.killDirectChild(process.processIdentifier)
    }

    private func closeWriters() -> Bool {
        let output: Void? = try? stdout.writing.close()
        let errors: Void? = try? stderr.writing.close()
        return output != nil && errors != nil
    }

    private func endBeforeLaunch(_ status: ProgramCaptureResult.Status, error: String? = nil) {
        _ = closeWriters()
        publish(status, error: error, includesCapture: false)
        finishLifetime()
    }

    private func publish(
        _ status: ProgramCaptureResult.Status, number: Int32? = nil, error: String? = nil, includesCapture: Bool
    ) {
        let completion = state.withLock { state -> (Receiver, ProgramCaptureResult)? in
            guard let receive = state.receive.take() else { return nil }
            state.submitted = true
            var result = ProgramCaptureResult(
                status: status, code: status == .exited ? number : nil,
                signal: status == .signaled ? number : nil, error: error
            )
            if includesCapture {
                (result.stdout, result.stdoutTruncated) = state.stdout.take()
                (result.stderr, result.stderrTruncated) = state.stderr.take()
            }
            return (receive, result)
        }
        guard let (receive, result) = completion else { return }
        closeCapture()
        receive(result)
    }

    private func closeCapture() {
        timer.setEventHandler(handler: nil)
        timer.cancel()
        stdoutReader.setEventHandler(handler: nil)
        stdoutReader.cancel()
        stderrReader.setEventHandler(handler: nil)
        stderrReader.cancel()
    }

    private func finishLifetime() {
        process.terminationHandler = nil
        let (continuation, submitted) = state.withLock { ($0.continuation.take(), $0.submitted) }
        continuation?.resume(returning: submitted)
    }
}
