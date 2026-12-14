// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ApexBLE",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "ApexBLECore",
            targets: ["ApexBLECore"]
        )
    ],
    targets: [
        .target(
            name: "ApexBLECore",
            path: "ApexBLE/Core",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("StrictConcurrency")
            ]
        ),
        .testTarget(
            name: "ApexBLECoreTests",
            dependencies: ["ApexBLECore"],
            path: "ApexBLETests",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .enableUpcomingFeature("StrictConcurrency")
            ]
        )
    ]
)
