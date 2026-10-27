// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Marge",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Marge", targets: ["Marge"]),
        .library(name: "MargeCore", targets: ["MargeCore"]),
    ],
    targets: [
        .executableTarget(
            name: "Marge",
            dependencies: ["MargeCore"],
            path: "Sources/Marge",
            resources: [.copy("Octicons")]
        ),
        .target(
            name: "MargeCore",
            path: "Sources/MargeCore"
        ),
        .testTarget(
            name: "MargeCoreTests",
            dependencies: ["MargeCore"],
            path: "Tests/MargeCoreTests"
        ),
        .testTarget(
            name: "MargeTests",
            dependencies: ["Marge"],
            path: "Tests/MargeTests"
        ),
    ]
)
