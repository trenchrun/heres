// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "gitview",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "gitview", targets: ["gitview"]),
    ],
    targets: [
        .target(name: "GitCore"),
        .target(name: "RepoBuilder", dependencies: ["GitCore"]),
        .executableTarget(name: "gitview", dependencies: ["GitCore"]),
        .testTarget(name: "GitCoreTests", dependencies: ["GitCore", "RepoBuilder"]),
    ],
    swiftLanguageModes: [.v6]
)
