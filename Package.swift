// swift-tools-version:5.9
// The swift-tools-version declares the minimum version of Swift required to build this package.

import PackageDescription

let package = Package(
    name: "AudioMonitor",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(
            name: "AudioMonitor",
            type: .dynamic,
            targets: ["AudioMonitor"]),
    ],
    dependencies: [],
    targets: [
        // LuaSkin system library target (bridge to Objective-C framework)
        .systemLibrary(
            name: "CLuaSkin",
            path: "Sources/CLuaSkin",
            pkgConfig: nil,
            providers: [
                .brew(["hammerspoon"])
            ]
        ),
        
        // Core AudioMonitor library
        .target(
            name: "AudioMonitor",
            dependencies: ["CLuaSkin"],
            path: "Sources/AudioMonitor",
            exclude: ["Resources"],
            resources: [
                .copy("Resources/audiomonitor.lua")
            ],
            publicHeadersPath: nil,
            swiftSettings: [
                .unsafeFlags([
                    "-F", "/Applications/Hammerspoon.app/Contents/Frameworks",
                ])
            ],
            linkerSettings: [
                .linkedFramework("Foundation"),
                .linkedFramework("Cocoa"),
                .linkedFramework("AudioToolbox"),
                .unsafeFlags([
                    "-F", "/Applications/Hammerspoon.app/Contents/Frameworks",
                    "-framework", "LuaSkin",
                ])
            ]
        ),
    ]
)
