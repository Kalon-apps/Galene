// swift-tools-version: 6.3
import Foundation
import PackageDescription

let liveChecks = ProcessInfo.processInfo.environment["OMNIWM_LIVE_CHECKS"] != nil
let usesXCTestStandIn = ProcessInfo.processInfo.environment["OMNIWM_XCTEST_STAND_IN"] != nil && !FileManager.default.fileExists(
    atPath: "/var/db/xcode_select_link/Platforms/MacOSX.platform/Developer/Library/Frameworks/XCTest.framework"
)

let package = Package(
    name: "OmniWM",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(
            name: "OmniWM",
            targets: ["OmniWMApp"]
        ),
        .executable(
            name: "omniwmctl",
            targets: ["OmniWMCtl"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml.git", revision: "827506c90475e82d5a7f191f950fb3025cbdc0d6")
    ],
    targets: [
        .target(
            name: "OmniWMAutomation",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMIPC",
            dependencies: ["OmniWMAutomation"],
            path: "Sources/OmniWMIPC",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMLayerCorners",
            path: "Sources/OmniWMLayerCorners",
            cSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMLuau",
            path: "Sources/OmniWMLuau",
            exclude: ["LICENSE.txt", "lua_LICENSE.txt", "VERSION", "Bytecode/src/BytecodeGraph.cpp"],
            cxxSettings: [
                .headerSearchPath("Common/include"),
                .headerSearchPath("Ast/include"),
                .headerSearchPath("Bytecode/include"),
                .headerSearchPath("Compiler/include"),
                .headerSearchPath("VM/include"),
                .headerSearchPath("VM/src"),
                .unsafeFlags(["-O2"], .when(configuration: .debug)),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ]
        ),
        .target(
            name: "OmniWMScriptHost",
            dependencies: ["OmniWMLuau"],
            path: "Sources/OmniWMScriptHost",
            cxxSettings: [
                .headerSearchPath("../OmniWMLuau/Ast/include"),
                .headerSearchPath("../OmniWMLuau/Common/include"),
                .unsafeFlags(["-O2"], .when(configuration: .debug)),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ] + (liveChecks ? [.define("OMNIWM_LIVE_CHECKS")] : [])
        ),
        .target(
            name: "OmniWM",
            dependencies: [
                "OmniWMAutomation",
                "OmniWMIPC",
                "OmniWMLayerCorners",
                "OmniWMScriptHost",
                .product(name: "TOML", package: "swift-toml")
            ],
            path: "Sources/OmniWM",
            resources: [
                .process("Resources")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
                .interoperabilityMode(.C),
                .unsafeFlags([
                    "-Xfrontend", "-disable-round-trip-debug-types"
                ])
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuartzCore"),
                .linkedLibrary("c++"),
                .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])
            ]
        ),
        .executableTarget(
            name: "OmniWMApp",
            dependencies: ["OmniWM"],
            path: "Sources/OmniWMApp",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .executableTarget(
            name: "ProgramCaptureFixture",
            path: "Tests/ProgramCaptureFixture",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .executableTarget(
            name: "OmniWMCtl",
            dependencies: ["OmniWMAutomation", "OmniWMIPC"],
            path: "Sources/OmniWMCtl",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
    ],
    cxxLanguageStandard: .cxx17
)

let testDependencies: [Target.Dependency] = [
    "OmniWM", "OmniWMAutomation", "OmniWMCtl", "OmniWMLayerCorners", "OmniWMScriptHost", "ProgramCaptureFixture"
]
let testResources: [Resource] = [.copy("Fixtures")]
let testSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error)
] + (liveChecks ? [.define("OMNIWM_LIVE_CHECKS")] : [])

if usesXCTestStandIn {
    // Only the test runner of Xcode can link the code of a program, so the stand-in builds the CLI as a library.
    package.products.removeAll { $0.name == "omniwmctl" }
    package.targets.removeAll { $0.name == "OmniWMCtl" }
    package.targets += [
        .target(
            name: "OmniWMCtl",
            dependencies: ["OmniWMAutomation", "OmniWMIPC"],
            path: "Sources/OmniWMCtl",
            exclude: ["CLIEntry.swift"],
            swiftSettings: testSettings
        ),
        .target(name: "XCTest", path: "Tests/XCTestStandIn/XCTest", swiftSettings: testSettings),
        .target(
            name: "OmniWMTests",
            dependencies: testDependencies + ["XCTest"],
            path: "Tests/OmniWMTests",
            resources: testResources,
            swiftSettings: testSettings
        ),
        .executableTarget(
            name: "omniwm-tests",
            dependencies: ["OmniWMTests", "XCTest"],
            path: "Tests/XCTestStandIn/Runner",
            swiftSettings: testSettings
        ),
        .target(
            name: "StandInSelfTests",
            dependencies: ["XCTest"],
            path: "Tests/XCTestStandIn/SelfTests",
            swiftSettings: testSettings
        ),
        .executableTarget(
            name: "stand-in-self-tests",
            dependencies: ["StandInSelfTests", "XCTest"],
            path: "Tests/XCTestStandIn/SelfTestRunner",
            swiftSettings: testSettings
        )
    ]
} else {
    package.targets.append(
        .testTarget(
            name: "OmniWMTests",
            dependencies: testDependencies,
            path: "Tests/OmniWMTests",
            resources: testResources,
            swiftSettings: testSettings
        )
    )
}
