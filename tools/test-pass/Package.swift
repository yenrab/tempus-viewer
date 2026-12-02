// swift-tools-version:6.0
// TEST ONLY (requirement 4.9): signs a pass for a viewer's key with BEES's fixed test producer seed. It lives outside the
// viewer's build, and nothing of it may be in the viewer (the production check of requirement 4.9 looks for it).
import PackageDescription
import Foundation

let env = ProcessInfo.processInfo.environment
let here = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let beesRoot = env["BEES_ROOT"] ?? here.appendingPathComponent("../../../project-bees").standardized.path

let package = Package(
    name: "test-pass",
    platforms: [.macOS("26.0")],
    dependencies: [.package(name: "TempusClient", path: beesRoot + "/example_tempus_clients/swift")],
    targets: [
        .executableTarget(name: "test-pass", dependencies: [.product(name: "TempusClient", package: "TempusClient")],
                          path: "Sources/test-pass", swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
