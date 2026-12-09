// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MacPaint",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "MacPaint", targets: ["MacPaint"]),
               .executable(name: "MacPaintCoreChecks", targets: ["MacPaintCoreChecks"])],
    targets: [
        .target(name: "MacPaintCore", resources: [.process("Resources")]),
        .executableTarget(name: "MacPaint", dependencies: ["MacPaintCore"],
                          linkerSettings: [.linkedFramework("AppKit"), .linkedFramework("QuartzCore"), .linkedFramework("Vision")]),
        // Runs with Command Line Tools alone; a full Xcode/XCTest installation isn't required.
        .executableTarget(name: "MacPaintCoreChecks", dependencies: ["MacPaintCore"], path: "Tests/MacPaintCoreTests")
    ]
)
