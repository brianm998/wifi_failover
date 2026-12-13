// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WiFiFailover",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "WiFiFailoverCore", targets: ["WiFiFailoverCore"]),
    ],
    targets: [
        // Pure logic: health checks, switching policy, settings. No UI, no CoreWLAN
        // calls directly — those sit behind protocols so tests can fake them.
        .target(name: "WiFiFailoverCore"),
        .testTarget(name: "WiFiFailoverCoreTests", dependencies: ["WiFiFailoverCore"]),
    ]
)
