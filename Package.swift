// swift-tools-version: 6.3

import PackageDescription

let package = Package(
    name: "kastan-cli",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v12),
    ],
    products: [
        .executable(name: "kastan-cli", targets: ["KastanCommandLine"]),
    ],
    dependencies: [
        .package(url: "https://github.com/Glutexo/kastan.git", revision: "cca22da6a7663f0809e85c52eae1a41a8f28a549"),
    ],
    targets: [
        .executableTarget(
            name: "KastanCommandLine",
            dependencies: [.product(name: "Kastan", package: "kastan")],
            path: "Sources/KastanCLI",
            resources: [.process("Resources")]
        ),
        .testTarget(
            name: "KastanCLITests",
            dependencies: ["KastanCommandLine", .product(name: "Kastan", package: "kastan")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
