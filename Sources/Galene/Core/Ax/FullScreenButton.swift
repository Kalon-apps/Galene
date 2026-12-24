// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import ApplicationServices
import QuartzCore

enum FullScreenButton {
    static let corner = CGSize(width: 120, height: 64)

    static func mayLie(at point: CGPoint, in window: CGRect) -> Bool {
        CGRect(origin: window.origin, size: corner).contains(point)
    }

    static func frame(in window: AXUIElement) -> CGRect? {
        let deadline = CACurrentMediaTime() + TitleBarHitTest.budget
        AXUIElementSetMessagingTimeout(window, TitleBarHitTest.messagingTimeout)
        defer { AXUIElementSetMessagingTimeout(window, 0) }
        guard let button = AXUIElement.from(value("AXFullScreenButton", of: window, by: deadline)) else { return nil }
        AXUIElementSetMessagingTimeout(button, TitleBarHitTest.messagingTimeout)
        guard value(kAXEnabledAttribute, of: button, by: deadline) as? Bool == true,
              value(kAXSubroleAttribute, of: button, by: deadline) as? String == "AXFullScreenButton",
              let position = value(kAXPositionAttribute, of: button, by: deadline),
              let size = value(kAXSizeAttribute, of: button, by: deadline),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID()
        else { return nil }
        var frame = CGRect.zero
        guard AXValueGetValue(unsafeDowncast(position, to: AXValue.self), .cgPoint, &frame.origin),
              AXValueGetValue(unsafeDowncast(size, to: AXValue.self), .cgSize, &frame.size)
        else { return nil }
        return frame
    }

    private static func value(_ attribute: String, of element: AXUIElement, by deadline: CFTimeInterval) -> CFTypeRef? {
        guard CACurrentMediaTime() < deadline else { return nil }
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success ? value : nil
    }
}
