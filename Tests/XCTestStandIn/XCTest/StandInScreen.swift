// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 OmniNull — https://github.com/OmniNull/OmniWM

import AppKit
import Synchronization

/// The sandbox of the test processes has no connection to the window server, so AppKit reports no screen at all.
/// Tests that only convert coordinates get this one instead. It has no display number, because no display answers to one,
/// and AppKit itself still sees no screen, because it asks a screen for more than a subclass can answer.
final class StandInScreen: NSScreen {
    private nonisolated(unsafe) static let shared = StandInScreen()

    static func install() {
        guard NSScreen.screens.isEmpty else { return }
        replace(#selector(getter: NSScreen.screens), with: #selector(getter: standInScreens))
        replace(#selector(getter: NSScreen.main), with: #selector(getter: standInMain))
    }

    private static func replace(_ original: Selector, with replacement: Selector) {
        guard let current = class_getClassMethod(NSScreen.self, original),
              let new = class_getClassMethod(Self.self, replacement)
        else { return }
        method_setImplementation(current, method_getImplementation(new))
    }

    @objc private static var standInScreens: [NSScreen] {
        isAskedByAppKit ? [] : [shared]
    }

    @objc private static var standInMain: NSScreen? {
        isAskedByAppKit ? nil : shared
    }

    private enum Caller {
        case standIn
        case appKit
        case other
    }

    private static let callers = Mutex<[UInt: Caller]>([:])

    private static var isAskedByAppKit: Bool {
        Thread.callStackReturnAddresses.lazy.map { caller(at: $0.uintValue) }.first { $0 != .standIn } == .appKit
    }

    /// Finding the symbol of an address takes milliseconds in a program of this size, which tests of animations notice.
    private static func caller(at address: UInt) -> Caller {
        callers.withLock { callers in
            if let known = callers[address] { return known }
            var info = Dl_info()
            let found: Caller = if dladdr(UnsafeRawPointer(bitPattern: address), &info) == 0 {
                .other
            } else if let symbol = info.dli_sname, String(cString: symbol).contains("StandInScreen") {
                .standIn
            } else {
                String(cString: info.dli_fname).hasSuffix("/AppKit") ? .appKit : .other
            }
            callers[address] = found
            return found
        }
    }

    override var frame: NSRect {
        NSRect(x: 0, y: 0, width: 1512, height: 982)
    }

    override var visibleFrame: NSRect {
        NSRect(x: 0, y: 0, width: 1512, height: 944)
    }

    override var safeAreaInsets: NSEdgeInsets {
        NSEdgeInsets()
    }

    override var __auxiliaryTopLeftArea: NSRect {
        .zero
    }

    override var __auxiliaryTopRightArea: NSRect {
        .zero
    }

    override var localizedName: String {
        "Stand-in"
    }

    override var maximumFramesPerSecond: Int {
        60
    }

    override var colorSpace: NSColorSpace? {
        .sRGB
    }

    override var backingScaleFactor: CGFloat {
        2
    }

    override var deviceDescription: [NSDeviceDescriptionKey: Any] {
        [:]
    }

    override var __cgDirectDisplayID: CGDirectDisplayID {
        kCGNullDirectDisplay
    }

    override var description: String {
        "stand-in screen"
    }
}
