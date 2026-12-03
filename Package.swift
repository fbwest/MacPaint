// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PaintMac",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "PaintMac", targets: ["PaintMac"]),
               .executable(name: "PaintCoreChecks", targets: ["PaintCoreChecks"])],
    targets: [
        .target(name: "PaintCore"),
        .executableTarget(name: "PaintMac", dependencies: ["PaintCore"],
                          linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("Vision")]),
        // Runs with Command Line Tools alone; a full Xcode/XCTest installation isn't required.
        .executableTarget(name: "PaintCoreChecks", dependencies: ["PaintCore"], path: "Tests/PaintCoreTests")
    ]
)
