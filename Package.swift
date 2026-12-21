// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Rebranche",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "RebrancheCore", path: "Sources/RebrancheCore"),
        .executableTarget(
            name: "Rebranche",
            dependencies: ["RebrancheCore"],
            path: "Sources/Rebranche",
            linkerSettings: [.linkedFramework("NetFS")]
        ),
        .testTarget(
            name: "RebrancheCoreTests",
            dependencies: ["RebrancheCore"],
            path: "Tests/RebrancheCoreTests"
        ),
    ]
)
