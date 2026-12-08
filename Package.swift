// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "MediathekStudio",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "MediathekStudio",
            path: "Sources/MediathekStudio",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
