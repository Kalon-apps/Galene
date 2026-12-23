// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

@testable import OmniWM
import XCTest

extension XCTestCase {
    /// The workspace list is only derived while a client listens to it.
    @MainActor
    func subscribeToWorkspaceBar(of controller: WMController) async {
        let bridge = IPCApplicationBridge(
            controller: controller,
            appVersion: "0.0.0-test",
            sessionToken: "session",
            authorizationToken: "token"
        )
        controller.ipcApplicationBridge = bridge
        let stream = await bridge.stream(for: .workspaceBar)
        addTeardownBlock {
            withExtendedLifetime(stream) {}
            await bridge.shutdown()
        }
    }
}
