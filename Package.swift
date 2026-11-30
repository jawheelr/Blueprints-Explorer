// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "BlueprintsExplorer",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "BlueprintsExplorer", targets: ["BlueprintsExplorer"])
    ],
    targets: [
        .executableTarget(name: "BlueprintsExplorer", path: "Sources/BlueprintsExplorer")
    ]
)
