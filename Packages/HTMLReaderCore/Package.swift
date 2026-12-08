// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "HTMLReaderCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "HTMLReaderCore",
            targets: ["HTMLReaderCore"]
        )
    ],
    targets: [
        .target(
            name: "HTMLReaderCore",
            path: "Sources/HTMLReaderCore"
        ),
        .testTarget(
            name: "HTMLReaderCoreTests",
            dependencies: ["HTMLReaderCore"],
            path: "Tests/HTMLReaderCoreTests"
        )
    ]
)
