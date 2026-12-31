// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "TrackEngine",
    platforms: [
        .macOS(.v15),
        .iOS(.v18)
    ],
    products: [
        .library(
            name: "TrackEngine",
            targets: ["TrackEngine"]
        )
    ],
    targets: [
        .target(
            name: "TrackEngine",
            path: "Sources/TrackEngine"
        ),
        .testTarget(
            name: "TrackEngineTests",
            dependencies: ["TrackEngine"],
            path: "Tests/TrackEngineTests"
        )
    ]
)
