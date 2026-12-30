// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "first-light",
    platforms: [.macOS(.v15), .iOS(.v17)],
    products: [
        .library(name: "Apple1Core", targets: ["Apple1Core"]),
        .executable(name: "FirstLight", targets: ["FirstLight"]),
    ],
    targets: [
        // Mike Chambers' fake6502 (public domain), modified only to disable
        // the NES_CPU define, to make decimal-mode ADC/SBC store their BCD
        // result (the stock code overwrote it with the binary sum) without
        // the 65C02-only extra cycle, and to have RESET set I and clear D.
        .target(name: "CFake6502"),

        // The Apple-1 machine: memory map, PIA 6820, terminal section, ROMs.
        // Pure model code — no UI dependencies, portable to iPad/visionOS.
        .target(
            name: "Apple1Core",
            dependencies: ["CFake6502"],
            resources: [.copy("Resources/ROMs")]
        ),

        // Apple's Integer BASIC ROM, in its own resource bundle
        // (first-light_Apple1Software) so an app can leave it out by not
        // linking this target: the iOS app does not (rights gate, see
        // SoftwareGate.swift). Apple1Core finds the bundle by name at run
        // time and never imports this module.
        .target(
            name: "Apple1Software",
            resources: [.copy("Resources/ROMs")]
        ),

        .executableTarget(
            name: "FirstLight",
            dependencies: ["Apple1Core", "Apple1Software"],
            resources: [.copy("Resources")]
        ),

        .testTarget(
            name: "Apple1CoreTests",
            dependencies: ["Apple1Core", "Apple1Software"]
        ),

        // Controller-level + 6800-feature tests. Depends on the FirstLight
        // executable target (testable import); the tests never call start(),
        // so no Timer / NSEvent monitor / window is created.
        .testTarget(
            name: "FirstLightTests",
            dependencies: ["FirstLight"]
        ),
    ]
)
