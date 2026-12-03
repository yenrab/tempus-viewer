// swift-tools-version:6.0
// The SwiftUI host of the TEMPUS viewer. It links the Silica core and the C layer (build/libviewer_core.a, made by
// viewer/build.sh) and depends on BEES's Swift library in its own place (requirement 2.7), found through BEES_ROOT.
// Build it with viewer/build.sh, which sets BEES_ROOT, VIEWER_CORE_LIB and the OpenSSL flags.
import PackageDescription
import Foundation

let env = ProcessInfo.processInfo.environment
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let beesRoot = env["BEES_ROOT"] ?? here.appendingPathComponent("../../../project-bees").standardized.path
let coreLib = env["VIEWER_CORE_LIB"] ?? here.appendingPathComponent("../build").standardized.path

let package = Package(
    name: "TempusViewer",
    platforms: [.macOS("26.0")],
    dependencies: [
        .package(name: "TempusClient", path: beesRoot + "/example_tempus_clients/swift"),
    ],
    targets: [
        // the C layer's header; its code is in libviewer_core.a with the core
        .target(name: "CViewerHost", path: "Sources/CViewerHost"),
        .executableTarget(
            name: "TempusViewer",
            dependencies: ["CViewerHost", .product(name: "TempusClient", package: "TempusClient"), .product(name: "TempusNode", package: "TempusClient")],
            path: "Sources/TempusViewer",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.unsafeFlags(["-L", coreLib, "-lviewer_core"])]
        ),
    ]
)
