// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import Galene
import Synchronization
import XCTest

@MainActor
final class RuntimeStateStoreTests: XCTestCase {
    func testScreenRecordingPromptDeclinedDefaultsToFalseAndRoundTrips() throws {
        let directory = makeDirectory()
        let store = RuntimeStateStore(directory: directory, deferSaves: false)
        XCTAssertFalse(store.screenRecordingPromptDeclined)

        store.screenRecordingPromptDeclined = true

        XCTAssertEqual(try persistedState(store).screenRecordingPromptDeclined, true)
        XCTAssertTrue(RuntimeStateStore(directory: directory, deferSaves: false).screenRecordingPromptDeclined)
    }

    func testDeferredSavesCoalesceAndWriteOffMainThread() async throws {
        let directory = makeDirectory()
        let calls = Mutex<[(UInt32?, Bool)]>([])
        let store = RuntimeStateStore(directory: directory) { state, url in
            calls.withLock { $0.append((state.dimmedWindow, Thread.isMainThread)) }
            try RuntimeStateStore.writeState(state, to: url)
        }
        store.dimmedWindow = 1
        store.dimmedWindow = 2
        store.dimmedWindow = 3

        await store.waitForPendingSave()

        let writes = calls.withLock { $0 }
        XCTAssertEqual(writes.count, 1)
        XCTAssertEqual(writes.first?.0, 3)
        XCTAssertEqual(writes.first?.1, false)
        XCTAssertEqual(try persistedState(store).dimmedWindow, 3)
        let permissions = try FileManager.default.attributesOfItem(atPath: store.fileURL.path)[.posixPermissions]
        XCTAssertEqual((permissions as? NSNumber)?.intValue, 0o600)
    }

    func testFailedDeferredSaveRemainsAvailableToExplicitFlush() async throws {
        let directory = makeDirectory()
        try Data("blocked".utf8).write(to: directory)
        let store = RuntimeStateStore(directory: directory)
        store.dimmedWindow = 4
        await store.waitForPendingSave()
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))

        try FileManager.default.removeItem(at: directory)
        store.flushNow()

        XCTAssertEqual(try persistedState(store).dimmedWindow, 4)
    }

    func testImmediateSaveRemainsSynchronousAndRetryableAfterFailure() throws {
        let directory = makeDirectory()
        try Data("blocked".utf8).write(to: directory)
        let store = RuntimeStateStore(directory: directory, deferSaves: false)
        store.dimmedWindow = 4
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))

        try FileManager.default.removeItem(at: directory)
        store.flushNow()
        XCTAssertEqual(try persistedState(store).dimmedWindow, 4)
        store.dimmedWindow = 5
        XCTAssertEqual(try persistedState(store).dimmedWindow, 5)
    }

    func testUpdatesDuringWriteCoalesceToLatestSnapshot() async throws {
        let directory = makeDirectory()
        let writes = Mutex<[UInt32]>([])
        let releaseFirst = DispatchSemaphore(value: 0)
        let (started, continuation) = AsyncStream<Void>.makeStream()
        defer { releaseFirst.signal()
            continuation.finish()
        }
        var starts = started.makeAsyncIterator()
        let store = RuntimeStateStore(directory: directory) { state, url in
            let first = writes.withLock { values in
                values.append(state.dimmedWindow ?? 0)
                return values.count == 1
            }
            if first {
                continuation.yield(())
                releaseFirst.wait()
            }
            try RuntimeStateStore.writeState(state, to: url)
        }
        store.dimmedWindow = 1
        _ = await starts.next()
        store.dimmedWindow = 2
        store.dimmedWindow = 3
        releaseFirst.signal()
        await store.waitForPendingSave()

        XCTAssertEqual(writes.withLock { $0 }, [1, 3])
        XCTAssertEqual(try persistedState(store).dimmedWindow, 3)
    }

    func testOldAcknowledgmentCannotClearRestoredValueAfterSynchronousFlush() async throws {
        let directory = makeDirectory()
        let writes = Mutex<[UInt32]>([])
        let releaseFirst = DispatchSemaphore(value: 0)
        let (started, continuation) = AsyncStream<Void>.makeStream()
        defer { releaseFirst.signal()
            continuation.finish()
        }
        var starts = started.makeAsyncIterator()
        let store = RuntimeStateStore(directory: directory) { state, url in
            let first = writes.withLock { values in
                values.append(state.dimmedWindow ?? 0)
                return values.count == 1
            }
            if first {
                continuation.yield(())
                releaseFirst.wait()
            }
            try RuntimeStateStore.writeState(state, to: url)
        }
        store.dimmedWindow = 1
        _ = await starts.next()
        store.dimmedWindow = 2
        releaseFirst.signal()
        store.flushNow()
        XCTAssertEqual(try persistedState(store).dimmedWindow, 2)
        store.dimmedWindow = 1
        await store.waitForPendingSave()

        XCTAssertEqual(writes.withLock { $0 }, [1, 2, 1])
        XCTAssertEqual(try persistedState(store).dimmedWindow, 1)
    }

    func testFailureDoesNotDiscardNewerPendingSnapshot() async throws {
        let directory = makeDirectory()
        let attempts = Mutex<[UInt32]>([])
        let releaseFailure = DispatchSemaphore(value: 0)
        let (started, continuation) = AsyncStream<Void>.makeStream()
        defer { releaseFailure.signal()
            continuation.finish()
        }
        var starts = started.makeAsyncIterator()
        let store = RuntimeStateStore(directory: directory) { state, url in
            attempts.withLock { $0.append(state.dimmedWindow ?? 0) }
            if state.dimmedWindow == 6 {
                continuation.yield(())
                releaseFailure.wait()
                throw CocoaError(.fileWriteUnknown)
            }
            try RuntimeStateStore.writeState(state, to: url)
        }
        store.dimmedWindow = 6
        _ = await starts.next()
        store.dimmedWindow = 3
        releaseFailure.signal()
        await store.waitForPendingSave()

        XCTAssertEqual(attempts.withLock { $0 }, [6, 3])
        XCTAssertEqual(try persistedState(store).dimmedWindow, 3)
    }

    private func makeDirectory() -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("RuntimeStateStoreTests-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        return directory
    }

    private func persistedState(_ store: RuntimeStateStore) throws -> RuntimeState {
        try JSONDecoder().decode(RuntimeState.self, from: Data(contentsOf: store.fileURL))
    }
}

private extension RuntimeState {
    var dimmedWindow: UInt32? {
        inactiveDimmingRecords?.first?.windowId
    }
}

private extension RuntimeStateStore {
    var dimmedWindow: UInt32? {
        get { inactiveDimmingRecords.first?.windowId }
        set { inactiveDimmingRecords = newValue.map { [.init(windowId: $0, pid: 1, start: 1)] } ?? [] }
    }
}
