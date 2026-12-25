// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ChalkCore",
    defaultLocalization: "en",
    // macOS is listed so the tests can run quickly with `swift test`.
    platforms: [.iOS(.v18), .watchOS(.v11), .macOS(.v15)],
    products: [
        .library(name: "ChalkCore", targets: ["ChalkCore"]),
        // Apart, so that the watch app and the widgets don't carry a YAML library.
        .library(name: "ChalkPlanFormat", targets: ["ChalkPlanFormat"]),
    ],
    dependencies: [.package(url: "https://github.com/jpsim/Yams", from: "6.4.1")],
    targets: [
        .target(name: "ChalkCore", resources: [.process("Resources")]),
        .testTarget(name: "ChalkCoreTests", dependencies: ["ChalkCore"], resources: [.process("Resources")]),
        .target(name: "ChalkPlanFormat", dependencies: ["ChalkCore", .product(name: "Yams", package: "Yams")]),
        .testTarget(
            name: "ChalkPlanFormatTests", dependencies: ["ChalkPlanFormat"], resources: [.copy("Examples")]),
    ],
    swiftLanguageModes: [.v6]
)
