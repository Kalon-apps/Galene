// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit

@MainActor
final class NativeFullScreenReturn {
    static let step: Duration = .milliseconds(100)
    static let stepsToArrive = 50
    static let arriving: Duration = .milliseconds(600)
    static let settling: Duration = .milliseconds(300)
    static let answerTime: TimeInterval = 10
    static let insistence: TimeInterval = 2
    static let recent: TimeInterval = 20
    static let returnsWithinRecent = 3

    private struct Journey {
        let covers: Bool
        let place: CGRect?
        var askedAt: TimeInterval?
    }

    private weak var controller: WMController?
    private var journeys: [WindowToken: Journey] = [:]
    private var returns: [WindowToken: [TimeInterval]] = [:]
    private var tasks: [WindowToken: Task<Void, Never>] = [:]

    var now: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    var sleep: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    var showsWebContent: (pid_t) -> Bool = { WebContentApps.contains(NSRunningApplication(processIdentifier: $0)) }

    init(controller: WMController) {
        self.controller = controller
    }

    func windowEntered(_ token: WindowToken) {
        guard let controller, controller.settings.fullScreen.bringsAppsBack, controller.hasStartedServices,
              controller.layoutRefreshController.layoutState.hasCompletedInitialRefresh,
              let entry = controller.workspaceManager.entry(for: token), entry.axRef != nil,
              !isInsisting(token), !showsWebContent(token.pid)
        else { return }
        journeys[token] = Journey(covers: !controller.coversDisplay(entry), place: place(of: entry))
        tasks[token]?.cancel()
        tasks[token] = Task { [weak self] in await self?.bringBack(token) }
    }

    func windowReturned(_ token: WindowToken, enteredAs original: WindowToken) {
        guard let journey = journeys.removeValue(forKey: original) else { return }
        tasks.removeValue(forKey: original)?.cancel()
        guard let askedAt = journey.askedAt, now() - askedAt < Self.answerTime else { return }
        windowRekeyed(from: original, to: token)
        returns[token, default: []].append(now())
        tasks[token] = Task { [weak self] in await self?.settle(token, after: journey) }
    }

    func windowRekeyed(from old: WindowToken, to new: WindowToken) {
        guard old != new, let earlier = returns.removeValue(forKey: old) else { return }
        returns[new] = earlier + (returns[new] ?? [])
    }

    func windowRemoved(_ token: WindowToken) {
        tasks.removeValue(forKey: token)?.cancel()
        journeys[token] = nil
        returns[token] = nil
    }

    func stop() {
        for task in tasks.values { task.cancel() }
        tasks.removeAll()
        journeys.removeAll()
        returns.removeAll()
    }

    private func place(of entry: WindowState) -> CGRect? {
        guard entry.mode == .floating, let frame = entry.floatingState?.lastFrame,
              let monitor = controller?.workspaceManager.monitor(for: entry.workspaceId),
              !frame.size.isWithinFrameTolerance(of: monitor.frame.size)
        else { return nil }
        return frame
    }

    private func isInsisting(_ token: WindowToken) -> Bool {
        let latest = (returns[token] ?? []).filter { now() - $0 < Self.recent }
        returns[token] = latest.isEmpty ? nil : latest
        guard let last = latest.last else { return false }
        return now() - last < Self.insistence || latest.count >= Self.returnsWithinRecent
    }

    private func bringBack(_ original: WindowToken) async {
        for _ in 0 ..< Self.stepsToArrive {
            guard await pause(Self.step), let window = suspendedWindow(enteredAs: original) else {
                journeys[original] = nil
                return
            }
            guard controller?.workspaceManager.isWindowOnObservedNativeFullscreenSpace(window.windowId) == true
            else { continue }
            guard await pause(Self.arriving), let window = suspendedWindow(enteredAs: original) else { break }
            journeys[original]?.askedAt = now()
            controller?.commandHandler.leaveNativeFullscreen(window)
            return
        }
        journeys[original] = nil
    }

    private func settle(_ token: WindowToken, after journey: Journey) async {
        guard await pause(Self.settling), let controller, let entry = controller.workspaceManager.entry(for: token)
        else { return }
        if controller.coversDisplay(entry) != journey.covers {
            controller.toggleDisplayCover(of: token, comingFrom: journey.place)
        }
        guard journey.covers, await pause(.seconds(1)) else { return }
        controller.refreshDisplayCover(of: token)
        tasks[token] = nil
    }

    private func suspendedWindow(enteredAs original: WindowToken) -> WindowToken? {
        guard let record = controller?.workspaceManager.nativeFullscreenRecord(originalToken: original),
              record.transition == .suspended
        else { return nil }
        return record.currentToken
    }

    private func pause(_ duration: Duration) async -> Bool {
        do {
            try await sleep(duration)
            return !Task.isCancelled
        } catch {
            return false
        }
    }
}
