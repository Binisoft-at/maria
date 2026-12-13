// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MariaCore",
    platforms: [
        .iOS("26.0"),
        .macOS("26.0"),
        .watchOS("26.0"),
    ],
    products: [
        .library(name: "MariaCore", targets: ["MariaCore"]),
    ],
    targets: [
        .target(name: "MariaCore"),
        // Fixtures/exchange: the exchange test files (laid out like the shared App Group), partly from Thalia.
        .testTarget(name: "MariaCoreTests", dependencies: ["MariaCore"], resources: [.copy("Fixtures")]),
    ],
    swiftLanguageVersions: [.v5]
)
