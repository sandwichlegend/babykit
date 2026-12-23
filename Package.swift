// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Babylog",
    platforms: [.iOS(.v26), .macOS(.v26), .watchOS(.v26)],
    products: [
        .library(name: "BabylogCore", targets: ["BabylogCore"]),
        .library(name: "BabylogSync", targets: ["BabylogSync"]),
        .library(name: "BabylogWatchCore", targets: ["BabylogWatchCore"]),
    ],
    targets: [
        .target(name: "BabylogCore", resources: [.copy("Growth/References")]),
        .target(name: "BabylogSync", dependencies: ["BabylogCore"]),
        .target(name: "BabylogWatchCore", dependencies: ["BabylogCore"]),
        .testTarget(name: "BabylogCoreTests", dependencies: ["BabylogCore"], resources: [.copy("Fixtures")]),
        .target(name: "BabylogTestSupport", dependencies: ["BabylogSync"], path: "Tests/BabylogTestSupport"),
        .testTarget(name: "BabylogSyncTests", dependencies: ["BabylogSync", "BabylogTestSupport"]),
        .testTarget(
            name: "BabylogWatchCoreTests",
            dependencies: ["BabylogWatchCore", "BabylogCore", "BabylogSync", "BabylogTestSupport"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
