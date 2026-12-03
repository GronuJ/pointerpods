// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PointerPods",
    platforms: [.macOS(.v14)],
    targets: [
        // Pure logic (mapping, smoothing, display choice) so it can be unit tested.
        .target(name: "PointerCore"),
        // The menu-bar app: AirPods motion, overlay dot, hotkeys, menu.
        .executableTarget(name: "PointerPods", dependencies: ["PointerCore"]),
        .testTarget(name: "PointerCoreTests", dependencies: ["PointerCore"], resources: [.copy("Fixtures")]),
    ]
)
