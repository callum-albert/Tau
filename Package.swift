// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Tau",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Tau", targets: ["Tau"])
    ],
    targets: [
        .executableTarget(
            name: "Tau",
            path: "Sources/Tau",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
