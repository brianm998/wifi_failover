// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WiFiFailover",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "WiFiFailoverCore", targets: ["WiFiFailoverCore"]),
        .library(name: "WiFiFailoverUI", targets: ["WiFiFailoverUI"]),
        .executable(name: "WiFiFailoverApp", targets: ["WiFiFailoverApp"]),
        .executable(name: "ScreenshotTool", targets: ["ScreenshotTool"]),
    ],
    targets: [
        // Pure logic: health checks, switching policy, settings. No UI, no CoreWLAN
        // calls directly — those sit behind protocols so tests can fake them.
        .target(name: "WiFiFailoverCore"),
        .target(name: "WiFiFailoverUI", dependencies: ["WiFiFailoverCore"]),
        .executableTarget(name: "WiFiFailoverApp", dependencies: ["WiFiFailoverCore", "WiFiFailoverUI"]),
        .executableTarget(name: "ScreenshotTool", dependencies: ["WiFiFailoverUI", "WiFiFailoverCore"]),
        .testTarget(name: "WiFiFailoverCoreTests", dependencies: ["WiFiFailoverCore"]),
        .testTarget(name: "WiFiFailoverUITests", dependencies: ["WiFiFailoverCore", "WiFiFailoverUI"]),
        .testTarget(name: "WiFiFailoverAppTests", dependencies: ["WiFiFailoverApp"]),
    ]
)
