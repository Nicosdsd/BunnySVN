// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BunnyTree",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BunnyTree", targets: ["BunnyTree"]),
        .library(name: "SVNCore", targets: ["SVNCore"])
    ],
    targets: [
        .target(
            name: "SVNCore",
            path: "Sources/SVNCore"
        ),
        .executableTarget(
            name: "BunnyTree",
            dependencies: ["SVNCore"],
            path: "Sources/BunnyTree"
        ),
        .testTarget(
            name: "SVNCoreTests",
            dependencies: ["SVNCore"],
            path: "Tests/SVNCoreTests"
        )
    ]
)
