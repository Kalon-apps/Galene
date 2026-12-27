// SPDX-License-Identifier: GPL-2.0-only

import AppKit
import SwiftUI

/// Says once that an app on the list is no longer opened again, and why.
@MainActor
final class KeepRunningNotice {
    private static let surfaceID = "keep-running-notice"
    private let registry: OwnedWindowRegistry
    private let openSettings: @MainActor () -> Void
    private(set) var panel: NSPanel?

    init(ownedWindowRegistry: OwnedWindowRegistry, openSettings: @escaping @MainActor () -> Void) {
        registry = ownedWindowRegistry
        self.openSettings = openSettings
    }

    isolated deinit {
        close()
    }

    func show(_ app: KeepRunning.App, _ trouble: KeepRunning.Trouble) {
        close()
        let text = Self.text(app.name, trouble)
        let panel = NoticePanel(contentRect: .zero, registry: registry, surfaceID: Self.surfaceID)
        let host = NSHostingView(rootView: KeepRunningNoticeView(
            title: text.title, message: text.message,
            openSettings: { [weak self] in
                self?.close()
                self?.openSettings()
            },
            dismiss: { [weak self] in self?.close() }
        ))
        panel.contentView = host
        if let screen = NSScreen.screen(containing: NSEvent.mouseLocation) ?? NSScreen.main {
            panel.setFrame(
                SecureInputIndicatorController.panelFrame(size: host.fittingSize, visibleFrame: screen.visibleFrame),
                display: true
            )
        }
        panel.orderFrontRegardless()
        self.panel = panel
    }

    static func text(_ name: String, _ trouble: KeepRunning.Trouble) -> (title: String, message: String) {
        switch trouble {
        case .endsTooOften:
            (
                "\(name) keeps ending",
                "It ended three times within a minute, so Galene has stopped opening it again. Open it yourself when it works."
            )
        case .incomplete:
            (
                "\(name) was not opened again",
                "Some of its files are missing or were changed. Install it again and open it."
            )
        case let .notOpened(reason):
            ("\(name) could not be opened again", reason)
        }
    }

    private func close() {
        guard let panel else { return }
        registry.unregister(surfaceId: Self.surfaceID)
        panel.close()
        self.panel = nil
    }
}

private struct KeepRunningNoticeView: View {
    let title: String
    let message: String
    let openSettings: () -> Void
    let dismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(title, systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark", action: dismiss)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
            }
            Text(message)
            Button("Always Keep Running…", action: openSettings)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16)
        .frame(width: 414, alignment: .leading)
        .galeneGlassEffect(in: RoundedRectangle(cornerRadius: 12))
    }
}
