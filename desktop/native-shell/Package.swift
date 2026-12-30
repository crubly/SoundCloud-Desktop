// swift-tools-version: 6.0
// Native SwiftUI shell for SoundCloud Desktop (macOS only).
// The Rust core is linked as a staticlib — build it first with
// `scripts/build-core.sh` (or `scripts/bundle.sh`, which does everything).

import Foundation
import PackageDescription

// `SC_CORE_LIB_DIR` overrides the staticlib location (CI cross builds use
// target/<triple>/release).
let coreLibDir = ProcessInfo.processInfo.environment["SC_CORE_LIB_DIR"]
    ?? URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()
    .appendingPathComponent("../src-tauri/target/release")
    .standardized.path

let package = Package(
    name: "SoundCloudNative",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    targets: [
        .target(
            name: "CScCore",
            path: "Sources/CScCore",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "SoundCloud",
            dependencies: ["CScCore"],
            path: "Sources/SoundCloud",
            resources: [.process("Resources")],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                // Link the staticlib by path: with `-l` the linker prefers the
                // cdylib sitting next to it and the app would depend on a
                // dylib from the build machine (crash at launch elsewhere).
                .unsafeFlags(["\(coreLibDir)/libsoundcloud_desktop_lib.a"]),
                .linkedLibrary("iconv"),
                .linkedLibrary("c++"),
                .linkedLibrary("objc"),
                .linkedFramework("AppKit"),
                .linkedFramework("AudioToolbox"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("CloudKit"),
                .linkedFramework("CoreAudio"),
                .linkedFramework("CoreData"),
                .linkedFramework("CoreFoundation"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreMedia"),
                .linkedFramework("CoreText"),
                .linkedFramework("CoreVideo"),
                .linkedFramework("Foundation"),
                .linkedFramework("MediaPlayer"),
                .linkedFramework("QuartzCore"),
                .linkedFramework("Security"),
                .linkedFramework("SystemConfiguration"),
                .linkedFramework("WebKit"),
            ]
        ),
    ]
)
