// SPDX-License-Identifier: GPL-2.0-only

import ApplicationServices
import Foundation
@testable import Galene
import XCTest

/// Closing the last window must not carry the user off to another workspace.
@MainActor
final class StayOnWorkspaceTests: XCTestCase {
    private let layouts: [LayoutType] = [.dwindle, .niri]

    func testQuittingTheLastWindowStays() throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            desk.quit(desk.front)
            desk.macOSActivates(desk.elsewhere)
            desk.assertStayedEmpty()
        }
    }

    func testClosingTheLastWindowOfALivingAppStays() throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            desk.close(desk.front)
            desk.macOSActivates(desk.elsewhere)
            desk.assertStayedEmpty()
        }
    }

    func testItStaysWhenMacOSActivatesTheOtherAppFirst() throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            desk.gone.insert(desk.front)
            desk.macOSActivates(desk.elsewhere)
            desk.assertStayed()
            desk.quit(desk.front)
            desk.assertStayedEmpty()
        }
    }

    /// However the last window is closed, the user stays where they are, and Galene rests on the empty workspace.
    func testEveryWayToCloseTheLastWindowStays() async throws {
        for layout in layouts {
            for way in Desk.Way.allCases {
                let desk = try Desk(layout: layout)
                defer { desk.stop() }
                await desk.close(desk.front, by: way)
                desk.macOSActivates(desk.elsewhere)
                desk.assertStayedEmpty()
                XCTAssertEqual(desk.askedToQuit, way == .optionQ ? [desk.front.pid] : [], "\(layout) \(way)")
            }
        }
    }

    /// An app may put another window in the place of a closed one, so Galene waits a moment, however it was closed.
    func testEveryWayToCloseTheLastWindowWaitsAndStays() async throws {
        for layout in layouts {
            for way in Desk.Way.allCases {
                for macOSIsFirst in [false, true] {
                    let desk = try Desk(layout: layout)
                    defer { desk.stop() }
                    await desk.closeAndWait(desk.front, by: way) {
                        if macOSIsFirst { desk.macOSActivates(desk.elsewhere) }
                    }
                    if !macOSIsFirst { desk.macOSActivates(desk.elsewhere) }
                    desk.assertStayedEmpty()
                    XCTAssertEqual(desk.askedToQuit, way == .optionQ ? [desk.front.pid] : [], "\(layout) \(way)")
                }
            }
        }
    }

    /// However a window is closed that was not the last one, its neighbour gets the keyboard.
    func testEveryWayToCloseAWindowGivesTheKeyboardToItsNeighbour() async throws {
        for layout in layouts {
            for way in Desk.Way.allCases {
                let desk = try Desk(layout: layout)
                defer { desk.stop() }
                let neighbour = desk.addNeighbour()
                await desk.close(desk.front, by: way)
                desk.macOSActivates(desk.elsewhere)
                desk.assertStayed()
                XCTAssertEqual(
                    desk.controller.intentLedger.activeManagedRequest?.token, neighbour, "\(layout) \(way)"
                )
            }
        }
    }

    /// Cmd+M on the last window, when its app has another window elsewhere. Either notice may come first.
    func testMinimizingTheLastWindowStays() throws {
        for layout in layouts {
            for macOSIsFirst in [false, true] {
                let desk = try Desk(layout: layout)
                defer { desk.stop() }
                let sibling = WindowToken(pid: desk.front.pid, windowId: 971_705)
                desk.trackHidden(sibling)
                desk.minimized.insert(desk.front)
                if !macOSIsFirst { try desk.tellMinimized(desk.front) }
                desk.macOSActivates(sibling)
                if macOSIsFirst { try desk.tellMinimized(desk.front) }
                desk.assertStayed()
                XCTAssertNotEqual(desk.controller.workspaceManager.nativeManagedFocusToken, sibling)
            }
        }
    }

    func testAnAppChosenLongAfterMinimizingIsFollowed() throws {
        let desk = try Desk()
        defer { desk.stop() }
        desk.minimized.insert(desk.front)
        try desk.tellMinimized(desk.front)
        desk.now += 3
        desk.lastInput = desk.now - 0.1
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testAWindowThatIsLeftGetsTheKeyboard() throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            let neighbour = desk.addNeighbour()
            desk.gone.insert(desk.front)
            desk.macOSActivates(desk.elsewhere)
            desk.assertStayed()
            XCTAssertEqual(desk.controller.intentLedger.activeManagedRequest?.token, neighbour)
            XCTAssertTrue(desk.activated.isEmpty || desk.activated == [neighbour.pid])
        }
    }

    func testAnAppChosenRightAfterClosingIsFollowed() throws {
        let desk = try Desk()
        defer { desk.stop() }
        desk.quit(desk.front)
        desk.now += 0.2
        desk.lastInput = desk.now - 0.01
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testAnAppChosenLaterIsFollowed() throws {
        let desk = try Desk()
        defer { desk.stop() }
        desk.quit(desk.front)
        desk.now += WindowDepartures.window + 0.1
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testSwitchingAppsWhileEverythingStaysOpenIsFollowed() throws {
        let desk = try Desk()
        defer { desk.stop() }
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testAWindowClosingInTheBackgroundChangesNothing() throws {
        let desk = try Desk()
        defer { desk.stop() }
        let neighbour = desk.addNeighbour()
        desk.quit(neighbour)
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    /// An app may need seconds to quit after its last window. That is no reason to be carried off either.
    func testAnAppThatEndsLongAfterItsWindowStays() async throws {
        for layout in layouts {
            for way in Desk.Way.allCases {
                for delay in [0.65, 3] {
                    for macOSTellsTheEndFirst in [true, false] {
                        let desk = try Desk(layout: layout)
                        defer { desk.stop() }
                        await desk.closeAndWait(desk.front, by: way, appEndsAfter: delay) {
                            if !macOSTellsTheEndFirst { desk.macOSActivates(desk.elsewhere) }
                        }
                        desk.now += 0.3
                        if macOSTellsTheEndFirst { desk.macOSActivates(desk.elsewhere) }
                        desk.assertStayedEmpty()
                    }
                }
            }
        }
    }

    func testAPressAfterTheWindowWentIsFollowedAlsoWhenItsAppEndsLater() async throws {
        for way in Desk.Way.allCases {
            for (press, delay) in [(0.3, 0.65), (0.3, 3), (2.9, 3), (3.1, 3)] {
                let desk = try Desk()
                defer { desk.stop() }
                let closed = desk.now
                await desk.closeAndWait(desk.front, by: way, appEndsAfter: delay)
                desk.now += 0.3
                desk.lastInput = closed + press
                desk.macOSActivates(desk.elsewhere)
                desk.assertFollowed()
            }
        }
    }

    /// An app with two windows here: the first was closed a while ago, the second goes with the app.
    func testAnAppThatEndsWithItsSecondWindowStays() async throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            let second = desk.addNeighbour(WindowToken(pid: desk.front.pid, windowId: 971_704))
            await desk.closeAndWait(desk.front, by: .commandW)
            desk.use(second)
            desk.now += 3
            desk.lastInput = desk.now - 0.1
            desk.appIsEnding(with: second)
            desk.macOSActivates(desk.elsewhere)
            desk.assertStayed()
        }
    }

    func testAnotherAppEndingDoesNotKeepTheUserHere() async throws {
        let desk = try Desk()
        defer { desk.stop() }
        await desk.closeAndWait(desk.front, by: .commandW)
        desk.now += 3
        desk.appEnds(971_699)
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testTheEndOfAnAppCountsOnlyOnce() async throws {
        let desk = try Desk()
        defer { desk.stop() }
        await desk.closeAndWait(desk.front, by: .commandW, appEndsAfter: 3)
        desk.now += WindowDepartures.window + 0.1
        desk.appEnds(desk.front.pid)
        desk.macOSActivates(desk.elsewhere)
        desk.assertFollowed()
    }

    func testAWindowOpenedMeanwhileIsNotTakenForAnEmptyWorkspace() async throws {
        for layout in layouts {
            let desk = try Desk(layout: layout)
            defer { desk.stop() }
            await desk.closeAndWait(desk.front, by: .commandW, appEndsAfter: 3) {
                desk.use(desk.addNeighbour())
            }
            desk.macOSActivates(desk.elsewhere)
            desk.assertFollowed()
        }
    }

    /// A swipe or the pointer takes the user elsewhere without a press.
    func testAUserWhoIsElsewhereIsNotPulledBack() async throws {
        for elsewhere in Desk.Elsewhere.allCases {
            let desk = try Desk()
            defer { desk.stop() }
            await desk.closeAndWait(desk.front, by: .commandW, appEndsAfter: 3) { desk.go(to: elsewhere) }
            desk.macOSActivates(desk.elsewhere)
            desk.assertFollowed()
        }
    }

    func testOnlyAClearAnswerFromMacOSMeansTheWindowIsGone() {
        let token = WindowToken(pid: 1, windowId: 7)
        let info = WindowServerInfo(id: 7, pid: 1, level: 0, frame: .zero)
        XCTAssertTrue(WindowDepartures.isGone(token, in: { _ in [:] }))
        XCTAssertFalse(WindowDepartures.isGone(token, in: { _ in [7: info] }))
        XCTAssertFalse(WindowDepartures.isGone(token, in: { _ in nil }))
    }

    /// A desk with the front window on the shown workspace and another app on a hidden one.
    @MainActor
    private final class Desk {
        private final class Effects { var activated: [pid_t] = [] }

        enum Way: CaseIterable { case optionQ, redButton, commandW }
        enum Elsewhere: CaseIterable { case otherWorkspace, otherDisplay }

        let controller: WMController
        let front = WindowToken(pid: 971_601, windowId: 971_701)
        let elsewhere = WindowToken(pid: 971_602, windowId: 971_702)
        let monitor: Monitor
        let otherMonitor: Monitor
        let shown: WorkspaceDescriptor.ID
        let hidden: WorkspaceDescriptor.ID
        let other: WorkspaceDescriptor.ID
        var gone: Set<WindowToken> = []
        var minimized: Set<WindowToken> = []
        /// The window macOS names for an app with several.
        private var keyed: [pid_t: WindowToken] = [:]
        private var ended: Set<pid_t> = []
        var now: TimeInterval = 1000
        /// The key press that closed the window.
        var lastInput: TimeInterval = 999.9
        private var frontmost: pid_t? = 971_601
        private let effects = Effects()
        private(set) var askedToQuit: [pid_t] = []
        var activated: [pid_t] { effects.activated }

        init(layout: LayoutType = .dwindle) throws {
            let effects = effects
            controller = WindowAdmissionTestSupport.controller(
                prefix: "StayOnWorkspaceTests",
                windowFocusOperations: WindowFocusOperations(
                    activateApp: { effects.activated.append($0) },
                    focusSpecificWindow: { _, _, _ in },
                    raiseWindow: { _ in }
                )
            )
            controller.settings.animationsEnabled = false
            controller.settings.focus.moveMouseToFocusedWindow = false
            monitor = Monitor(
                id: .init(displayId: 971_600), displayId: 971_600,
                frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 860),
                hasNotch: false, name: "Stay Test"
            )
            otherMonitor = Monitor(
                id: .init(displayId: 971_610), displayId: 971_610,
                frame: CGRect(x: 1440, y: 0, width: 1440, height: 900),
                visibleFrame: CGRect(x: 1440, y: 0, width: 1440, height: 860),
                hasNotch: false, name: "Stay Test 2"
            )
            controller.workspaceManager.applyMonitorConfigurationChange([monitor])
            shown = try XCTUnwrap(WindowAdmissionTestSupport.workspace(
                named: "91", layoutType: layout, controller: controller
            ))
            hidden = try XCTUnwrap(WindowAdmissionTestSupport.workspace(
                named: "92", layoutType: layout, controller: controller
            ))
            other = try XCTUnwrap(WindowAdmissionTestSupport.workspace(
                named: "93", layoutType: layout, controller: controller
            ))
            _ = controller.workspaceManager.focusWorkspace(id: shown)
            controller.niriLayoutHandler.enableNiriLayout()
            controller.dwindleLayoutHandler.enableDwindleLayout()
            track(front, in: shown)
            track(elsewhere, in: hidden)
            _ = controller.workspaceManager.setManagedFocus(front, in: shown, onMonitor: monitor.id)
            controller.layoutRefreshController.resetState()
            let handler = controller.axEventHandler
            handler.frontmostApplicationPIDProvider = { [weak self] in self?.frontmost }
            handler.applicationIsHiddenProvider = { _ in false }
            handler.applicationIsTerminatedProvider = { [weak self] in self?.ended.contains($0) == true }
            handler.windowInfoProvider = { _ in nil }
            handler.departures.now = { [weak self] in self?.now ?? 0 }
            handler.departures.secondsSinceUserInput = { [weak self] in self.map { $0.now - $0.lastInput } ?? 0 }
            handler.departures.isWindowGone = { [weak self] in self?.gone.contains($0) == true }
            handler.departures.isWindowMinimized = { [weak self] reference in
                self?.minimized.contains { $0.windowId == reference.windowId } == true
            }
            controller.factResolver.factProvider = { [weak self] pid in
                let manager = self?.controller.workspaceManager
                let named = self?.keyed[pid].flatMap { manager?.entry(for: $0)?.axRef }
                guard let reference = named ?? manager?.entries(forPid: pid).first?.axRef else { return nil }
                return FocusedWindowFact(axRef: reference, isFullscreen: false, isSystemModalSurface: false)
            }
            controller.hasStartedServices = true
            controller.eventIntake.open(sink: controller.eventInterpreter)
        }

        private func track(_ token: WindowToken, in workspace: WorkspaceDescriptor.ID) {
            _ = WindowAdmissionTestSupport.track(token, in: workspace, controller: controller)
            controller.workspaceManager.withEngineMutationScope(in: workspace) {
                switch controller.workspaceManager.activeLayoutKind(for: workspace) {
                case .niri: _ = controller.niriEngine?.addWindow(token: token, to: workspace, afterSelection: nil)
                case .dwindle:
                    _ = controller.dwindleEngine?.addWindow(token: token, to: workspace, activeWindowFrame: nil)
                }
            }
        }

        func addNeighbour(_ token: WindowToken = .init(pid: 971_603, windowId: 971_703)) -> WindowToken {
            track(token, in: shown)
            return token
        }

        func trackHidden(_ token: WindowToken) {
            track(token, in: hidden)
        }

        func tellMinimized(_ token: WindowToken) throws {
            let reference = try XCTUnwrap(controller.workspaceManager.entry(for: token)?.axRef)
            controller.axEventHandler.handleWindowMinimized(pid: token.pid, axRef: reference, minimized: true)
            drain()
        }

        func quit(_ token: WindowToken) {
            gone.insert(token)
            appEnds(token.pid)
        }

        /// The window is off the screen, and macOS has not told yet that it or its app is gone.
        func appIsEnding(with token: WindowToken) {
            gone.insert(token)
            ended.insert(token.pid)
            _ = controller.axEventHandler.updateWindowNativeWithdrawalState(true, token: token, requestRefresh: false)
        }

        func appEnds(_ pid: pid_t) {
            ended.insert(pid)
            XCTAssertTrue(controller.eventIntake.enqueue(.application(.terminated(pid: pid, frontmostPID: frontmost))))
            drain()
        }

        func use(_ token: WindowToken) {
            _ = controller.workspaceManager.setManagedFocus(token, in: shown, onMonitor: monitor.id)
        }

        func go(to elsewhere: Elsewhere) {
            switch elsewhere {
            case .otherWorkspace: _ = controller.workspaceManager.focusWorkspace(id: other)
            case .otherDisplay:
                controller.workspaceManager.applyMonitorConfigurationChange([monitor, otherMonitor])
                _ = controller.workspaceManager.setInteractionMonitor(otherMonitor.id)
                XCTAssertEqual(visible, shown)
            }
        }

        func close(_ token: WindowToken) {
            gone.insert(token)
            controller.axEventHandler.handleRemoved(token: token)
            drain()
        }

        /// Option+Q runs Galene's own command, which also ends the app. The other two close only the window.
        private func askToClose(_ token: WindowToken, by way: Way) {
            switch way {
            case .commandW: break
            case .redButton: controller.axEventHandler.noteMouseFocusIntent(token: token)
            case .optionQ:
                controller.frontAppProvider = { (token.pid, nil) }
                controller.windowCloser = WindowCloser(system: .init(
                    pressClose: { _ in .pressed },
                    openWindows: { [weak self] pid in
                        guard let self else { return [] }
                        let known = controller.workspaceManager.entries(forPid: pid).map(\.windowId)
                        return Set(known).union(gone.contains(token) ? [] : [token.windowId])
                    },
                    shownWindows: { [weak self] _ in self?.gone.contains(token) == false ? [token.windowId] : [] },
                    askToQuit: { [weak self] in self?.askedToQuit.append($0) },
                    force: { _ in XCTFail("nothing is stuck") },
                    isRunning: { [weak self] _ in self?.askedToQuit.isEmpty == true },
                    now: { .zero }, sleep: { _ in await Task.yield() }
                ))
                XCTAssertEqual(controller.closeFocusedWindow(), .executed)
            }
        }

        private func finishClosing(_ token: WindowToken, by way: Way) async {
            guard way == .optionQ else { return }
            await controller.windowCloser.running[token.pid]?.value
            quit(token)
        }

        func close(_ token: WindowToken, by way: Way) async {
            askToClose(token, by: way)
            close(token)
            await finishClosing(token, by: way)
        }

        /// As with a real window: macOS reports it gone, and Galene keeps its place until the wait is over.
        /// Its app ends the given time after the window; without one only Option+Q ends it, and at once.
        func closeAndWait(
            _ token: WindowToken, by way: Way, appEndsAfter delay: TimeInterval? = nil,
            meanwhile: () -> Void = {}
        ) async {
            let closed = now
            let manager = controller.workspaceManager
            manager.setManagedReplacementMetadata(
                ManagedReplacementMetadata(
                    bundleId: "dev.galene.tests.stay", workspaceId: shown, mode: .tiling,
                    role: kAXWindowRole as String, subrole: kAXStandardWindowSubrole as String, title: "front",
                    windowLevel: 0, parentWindowId: nil, frame: CGRect(x: 0, y: 0, width: 1440, height: 860)
                ),
                for: token
            )
            askToClose(token, by: way)
            gone.insert(token)
            controller.axEventHandler.handleCGSEvent(.closed(windowId: UInt32(token.windowId)))
            await controller.axEventHandler.lifecycleQueries.task?.value
            XCTAssertNotNil(manager.entry(for: token), "\(way) must wait like every other way")
            XCTAssertTrue(askedToQuit.isEmpty)
            if delay == nil { meanwhile() }
            await controller.axEventHandler.awaitPendingManagedReplacementBursts(for: [token.pid])
            now += 0.15
            XCTAssertNil(manager.entry(for: token), "\(way)")
            drain()
            guard let delay else { return await finishClosing(token, by: way) }
            if way == .optionQ { await controller.windowCloser.running[token.pid]?.value }
            now = closed + delay
            ended.insert(token.pid)
            meanwhile()
            quit(token)
        }

        func macOSActivates(_ token: WindowToken) {
            frontmost = token.pid
            keyed[token.pid] = token
            XCTAssertTrue(controller.eventIntake.enqueue(.application(.activated(pid: token.pid))))
            drain()
        }

        private func drain() {
            for _ in 0 ..< 3 { controller.eventIntake.drainNow() }
        }

        private var visible: WorkspaceDescriptor.ID? {
            controller.workspaceManager.activeWorkspace(on: monitor.id)?.id
        }

        func assertStayed(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(visible, shown, file: file, line: line)
            XCTAssertNotEqual(controller.workspaceManager.nativeManagedFocusToken, elsewhere, file: file, line: line)
        }

        func assertStayedEmpty(file: StaticString = #filePath, line: UInt = #line) {
            assertStayed(file: file, line: line)
            XCTAssertNil(controller.workspaceManager.nativeManagedFocusToken, file: file, line: line)
            XCTAssertEqual(activated.last, getpid(), file: file, line: line)
        }

        func assertFollowed(file: StaticString = #filePath, line: UInt = #line) {
            XCTAssertEqual(visible, hidden, file: file, line: line)
            XCTAssertEqual(controller.workspaceManager.nativeManagedFocusToken, elsewhere, file: file, line: line)
        }

        func stop() {
            controller.eventIntake.close()
            controller.deadlineWheel.stop()
            controller.factResolver.stop()
            controller.layoutRefreshController.resetState()
        }
    }
}
