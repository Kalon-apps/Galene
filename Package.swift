// swift-tools-version: 6.3
import Foundation
import PackageDescription

let liveChecks = ProcessInfo.processInfo.environment["GALENE_LIVE_CHECKS"] != nil
let usesXCTestStandIn = ProcessInfo.processInfo.environment["GALENE_XCTEST_STAND_IN"] != nil && !FileManager.default.fileExists(
    atPath: "/var/db/xcode_select_link/Platforms/MacOSX.platform/Developer/Library/Frameworks/XCTest.framework"
)

let package = Package(
    name: "Galene",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(
            name: "Galene",
            targets: ["GaleneApp"]
        ),
        .executable(
            name: "galenectl",
            targets: ["GaleneCtl"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml.git", revision: "827506c90475e82d5a7f191f950fb3025cbdc0d6")
    ],
    targets: [
        .target(
            name: "GaleneAutomation",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "GaleneIPC",
            dependencies: ["GaleneAutomation"],
            path: "Sources/GaleneIPC",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "GaleneLayerCorners",
            path: "Sources/GaleneLayerCorners",
            cSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "GaleneLuau",
            path: "Sources/GaleneLuau",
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
            name: "GaleneScriptHost",
            dependencies: ["GaleneLuau"],
            path: "Sources/GaleneScriptHost",
            cxxSettings: [
                .headerSearchPath("../GaleneLuau/Ast/include"),
                .headerSearchPath("../GaleneLuau/Common/include"),
                .unsafeFlags(["-O2"], .when(configuration: .debug)),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ] + (liveChecks ? [.define("GALENE_LIVE_CHECKS")] : [])
        ),
        .target(
            name: "Galene",
            dependencies: [
                "GaleneAutomation",
                "GaleneIPC",
                "GaleneLayerCorners",
                "GaleneScriptHost",
                .product(name: "TOML", package: "swift-toml")
            ],
            path: "Sources/Galene",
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
            name: "GaleneApp",
            dependencies: ["Galene"],
            path: "Sources/GaleneApp",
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
            name: "GaleneCtl",
            dependencies: ["GaleneAutomation", "GaleneIPC"],
            path: "Sources/GaleneCtl",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        )
    ],
    cxxLanguageStandard: .cxx17
)

let testDependencies: [Target.Dependency] = [
    "Galene", "GaleneAutomation", "GaleneCtl", "GaleneLayerCorners", "GaleneScriptHost", "ProgramCaptureFixture"
]
let testResources: [Resource] = [.copy("Fixtures")]
let testSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .treatAllWarnings(as: .error)
] + (liveChecks ? [.define("GALENE_LIVE_CHECKS")] : [])

if usesXCTestStandIn {
    // Only the test runner of Xcode can link the code of a program, so the stand-in builds the CLI as a library.
    package.products.removeAll { $0.name == "galenectl" }
    package.targets.removeAll { $0.name == "GaleneCtl" }
    package.targets += [
        .target(
            name: "GaleneCtl",
            dependencies: ["GaleneAutomation", "GaleneIPC"],
            path: "Sources/GaleneCtl",
            exclude: ["CLIEntry.swift"],
            swiftSettings: testSettings
        ),
        .target(name: "XCTest", path: "Tests/XCTestStandIn/XCTest", swiftSettings: testSettings),
        .target(
            name: "GaleneTests",
            dependencies: testDependencies + ["XCTest"],
            path: "Tests/GaleneTests",
            resources: testResources,
            swiftSettings: testSettings
        ),
        .executableTarget(
            name: "galene-tests",
            dependencies: ["GaleneTests", "XCTest"],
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
            name: "GaleneTests",
            dependencies: testDependencies,
            path: "Tests/GaleneTests",
            resources: testResources,
            swiftSettings: testSettings
        )
    )
}
