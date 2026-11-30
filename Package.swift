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
        .executableTarget(name: "gitview-cli", dependencies: ["GitCore"]),
        .executableTarget(name: "make-fixtures", dependencies: ["GitCore", "RepoBuilder"]),
        .testTarget(name: "GitCoreTests", dependencies: ["GitCore", "RepoBuilder"]),
        .testTarget(name: "CLITests", dependencies: ["gitview-cli"]),
        .testTarget(name: "AppTests", dependencies: ["gitview"]),
    ],
    swiftLanguageModes: [.v6]
)
