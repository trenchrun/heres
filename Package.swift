// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Heres",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Heres", targets: ["Heres"]),
    ],
    targets: [
        .target(name: "GitCore"),
        .target(name: "RepoBuilder", dependencies: ["GitCore"]),
        .target(name: "ProcessLookup", dependencies: ["GitCore"]),
        .target(name: "PDFPages", dependencies: ["GitCore"]),
        .executableTarget(name: "Heres", dependencies: ["GitCore", "ProcessLookup", "PDFPages"]),
        .executableTarget(name: "heres-cli", dependencies: ["GitCore", "ProcessLookup"]),
        .executableTarget(name: "make-fixtures", dependencies: ["GitCore", "RepoBuilder", "PDFPages"]),
        .executableTarget(name: "make-icon"),
        .testTarget(name: "GitCoreTests", dependencies: ["GitCore", "RepoBuilder"]),
        .testTarget(name: "CLITests", dependencies: ["heres-cli", "ProcessLookup", "RepoBuilder"]),
        .testTarget(name: "AppTests", dependencies: ["Heres", "RepoBuilder"]),
        .testTarget(name: "PDFPagesTests", dependencies: ["PDFPages", "RepoBuilder"]),
    ],
    swiftLanguageModes: [.v6]
)
