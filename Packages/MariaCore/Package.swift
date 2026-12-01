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
        .testTarget(name: "MariaCoreTests", dependencies: ["MariaCore"]),
    ],
    swiftLanguageVersions: [.v5]
)
