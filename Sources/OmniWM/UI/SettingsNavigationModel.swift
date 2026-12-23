// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import Observation

struct SettingsRoute: Equatable, Hashable {
    var section: SettingsSection
    var tab: String?
    var anchor: String?
    var itemID: String?
}

@MainActor
@Observable
final class SettingsNavigationModel {
    private(set) var route = SettingsRoute(section: .general)
    private(set) var pendingRoute: SettingsRoute?
    private(set) var hasPendingMonitorSetupPresentation = false
    let ruleEditorState = AppRulesEditorState()
    var searchText = ""

    var section: SettingsSection {
        get { route.section }
        set { request(SettingsRoute(section: newValue)) }
    }

    func request(_ destination: SettingsRoute) {
        guard route != destination else { return }
        if route.section == .appRules, ruleEditorState.isDirty {
            pendingRoute = destination
        } else {
            route = destination
            searchText = ""
        }
    }

    func discardAndNavigate() {
        guard let pendingRoute else { return }
        ruleEditorState.isDirty = false
        route = pendingRoute
        self.pendingRoute = nil
        searchText = ""
    }

    func cancelNavigation() {
        if pendingRoute?.section == .monitors || route.section != .monitors {
            hasPendingMonitorSetupPresentation = false
        }
        pendingRoute = nil
    }

    func selectTab(_ tab: String) {
        request(SettingsRoute(section: route.section, tab: tab))
    }

    func requestMonitorSetupPresentation() {
        request(SettingsRoute(section: .monitors))
        hasPendingMonitorSetupPresentation = true
    }

    func consumeMonitorSetupPresentationRequest() -> Bool {
        guard section == .monitors, hasPendingMonitorSetupPresentation else { return false }
        hasPendingMonitorSetupPresentation = false
        return true
    }
}
