// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Foundation
@testable import OmniWM
import XCTest

@MainActor
final class AppRelauncherTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testRelaunchOpensANewInstanceOnlyWhenTerminationIsConfirmed() async throws {
        let opener = root.appendingPathComponent("open.sh")
        let opened = root.appendingPathComponent("opened")
        try "#!/bin/sh\nprintf '%s\\n' \"$@\" > \"\(opened.path)\"\n"
            .write(to: opener, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: opener.path)
        let app = root.appendingPathComponent("OmniWM.app")
        let processIdentifier: pid_t = 4242

        for confirmed in [false, true] {
            let relaunchReturned = Flag()
            let quitReturned = expectation(description: "quit returned")
            var parked: pid_t = 0
            var relauncher: AppRelauncher?
            relauncher = AppRelauncher(
                bundleURL: app, processIdentifier: processIdentifier, opener: opener,
                terminate: {
                    XCTAssertTrue(relaunchReturned.value, "terminate ran inside relaunch")
                    XCTAssertNotNil(relauncher?.relaunchObserver)
                    parked = relauncher?.suspendedRelaunch ?? 0
                    if confirmed { relauncher?.resumeRelaunch() }
                    quitReturned.fulfill()
                }
            )
            let relaunching = try XCTUnwrap(relauncher)
            try relaunching.relaunch()
            XCTAssertEqual(getpgid(relaunching.suspendedRelaunch), relaunching.suspendedRelaunch)
            relaunchReturned.value = true
            await fulfillment(of: [quitReturned], timeout: failureBound)
            XCTAssertNil(relaunching.relaunchObserver)
            XCTAssertEqual(relaunching.suspendedRelaunch, 0)
            XCTAssertGreaterThan(parked, 0)
            var status: Int32 = -1
            if confirmed {
                XCTAssertEqual(waitpid(parked, &status, 0), parked)
                XCTAssertEqual(status, EXIT_SUCCESS)
            } else {
                XCTAssertEqual(waitpid(parked, &status, WNOHANG), -1, "the vetoed opener was not reaped")
                XCTAssertEqual(errno, ECHILD)
            }
            XCTAssertEqual(FileManager.default.fileExists(atPath: opened.path), confirmed)
        }
        XCTAssertEqual(
            try String(contentsOf: opened, encoding: .utf8),
            ["-n", app.path, "--args", AppRelaunch.argument, String(processIdentifier)].map { $0 + "\n" }.joined()
        )
    }

    func testRelaunchReportsASpawnFailureWithoutQuitting() throws {
        let relauncher = AppRelauncher(
            bundleURL: root.appendingPathComponent("OmniWM.app"),
            opener: root.appendingPathComponent("missing-open"),
            terminate: { XCTFail("quit although the relaunch could not be prepared") }
        )
        XCTAssertThrowsError(try relauncher.relaunch()) { error in
            XCTAssertEqual((error as? AppRelaunchError)?.status, ENOENT)
        }
        XCTAssertNil(relauncher.relaunchObserver)
        XCTAssertEqual(relauncher.suspendedRelaunch, 0)
    }

    func testRelaunchedInstanceWaitsForThePredecessorToExit() async throws {
        let predecessor = Process()
        predecessor.executableURL = URL(fileURLWithPath: "/bin/cat")
        let input = Pipe()
        predecessor.standardInput = input
        try predecessor.run()
        defer { if predecessor.isRunning { predecessor.terminate() } }
        let waiting = expectation(description: "about to wait")
        let returned = expectation(description: "wait returned")
        let identifier = predecessor.processIdentifier
        DispatchQueue.global().async {
            waiting.fulfill()
            XCTAssertTrue(AppRelaunch.awaitExit(of: identifier))
            XCTAssertTrue(Self.hasExited(identifier), "the wait returned before the predecessor exited")
            returned.fulfill()
        }
        await fulfillment(of: [waiting], timeout: failureBound)
        try input.fileHandleForWriting.close()
        await fulfillment(of: [returned], timeout: failureBound)
        predecessor.waitUntilExit()
        XCTAssertTrue(AppRelaunch.awaitExit(of: identifier))
    }

    private nonisolated static func hasExited(_ process: pid_t) -> Bool {
        var info = siginfo_t()
        guard waitid(P_PID, id_t(process), &info, WEXITED | WNOHANG | WNOWAIT) == 0 else { return errno == ECHILD }
        return info.si_pid == process
    }

    func testStartupWithoutARelaunchArgumentDoesNotWait() {
        AppRelaunch.awaitPredecessor(arguments: ["OmniWM"])
        AppRelaunch.awaitPredecessor(arguments: ["OmniWM", AppRelaunch.argument])
        AppRelaunch.awaitPredecessor(arguments: ["OmniWM", AppRelaunch.argument, "not-a-pid"])
        AppRelaunch.awaitPredecessor(arguments: ["OmniWM", AppRelaunch.argument, "0"])
        AppRelaunch.awaitPredecessor(arguments: ["OmniWM", AppRelaunch.argument, "-1"])
    }

    private final class Flag {
        var value = false
    }
}
