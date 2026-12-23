// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChalkCore",
    defaultLocalization: "en",
    // macOS is listed so the tests can run quickly with `swift test`.
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [.library(name: "ChalkCore", targets: ["ChalkCore"])],
    targets: [
        .target(name: "ChalkCore", resources: [.process("Resources")]),
        .testTarget(name: "ChalkCoreTests", dependencies: ["ChalkCore"]),
    ],
    swiftLanguageModes: [.v6]
)
