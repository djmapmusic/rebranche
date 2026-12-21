// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Rebranche",
    platforms: [.macOS(.v14)],
    dependencies: [
        // Mise à jour automatique (https://sparkle-project.org)
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.11.0"),
    ],
    targets: [
        .target(name: "RebrancheCore", path: "Sources/RebrancheCore"),
        .executableTarget(
            name: "Rebranche",
            dependencies: ["RebrancheCore", .product(name: "Sparkle", package: "Sparkle")],
            path: "Sources/Rebranche",
            linkerSettings: [
                .linkedFramework("NetFS"),
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"]),
            ]
        ),
        .testTarget(
            name: "RebrancheCoreTests",
            dependencies: ["RebrancheCore"],
            path: "Tests/RebrancheCoreTests"
        ),
    ]
)
