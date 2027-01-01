// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "PaneCommander",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(name: "PaneCommander", targets: ["PaneCommander"])
    ],
    targets: [
        .executableTarget(
            name: "PaneCommander",
            path: "Sources/PaneCommander",
            resources: [
                .copy("Resources/bin"),
                .copy("Resources/AppIcon.icns"),
                .process("Resources/Localization")
            ]
        ),
        .testTarget(
            name: "PaneCommanderTests",
            dependencies: ["PaneCommander"],
            path: "Tests/PaneCommanderTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
