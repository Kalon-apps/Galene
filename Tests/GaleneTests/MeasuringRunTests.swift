// SPDX-License-Identifier: GPL-2.0-only
// Copyright (C) 2026 Swarnim114

@testable import Galene
import XCTest

final class MeasuringRunTests: XCTestCase {
    func testOnlyTheOptionAsksForIt() {
        XCTAssertTrue(MeasuringRun.isAsked(arguments: ["/Applications/Galene.app/Contents/MacOS/Galene", "--measure-hidden-copy"]))
        XCTAssertFalse(MeasuringRun.isAsked(arguments: ["Galene"]))
        XCTAssertFalse(MeasuringRun.isAsked(arguments: ["--measure-hidden-copy"]), "the first is the program itself")
        XCTAssertFalse(MeasuringRun.isOn)
    }
}
