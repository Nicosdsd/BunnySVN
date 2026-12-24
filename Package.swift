// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BunnySVN",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "BunnySVN", targets: ["BunnySVN"]),
        .library(name: "SVNCore", targets: ["SVNCore"])
    ],
    targets: [
        .target(
            name: "SVNCore",
            path: "Sources/SVNCore"
        ),
        .executableTarget(
            name: "BunnySVN",
            dependencies: ["SVNCore"],
            path: "Sources/BunnySVN"
        ),
        .testTarget(
            name: "SVNCoreTests",
            dependencies: ["SVNCore"],
            path: "Tests/SVNCoreTests"
        )
    ]
)
