// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PrimeDonut",
    defaultLocalization: "en",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "PrimeDonutCore", targets: ["PrimeDonutCore"])
    ],
    targets: [
        .target(
            name: "PrimeDonutCore",
            path: "PrimeDonut",
            exclude: [
                "App/PrimeDonutApp.swift",
                "App/AppDependencies.swift",
                "Features",
                "Info.plist",
                "Resources/Secrets.local.plist",
                "Resources/Secrets.example.plist",
                "Resources/Assets.xcassets"
            ],
            sources: [
                "App/LocalizationManager.swift",
                "Domain",
                "Persistence",
                "Services/Security",
                "Services/Lyrics",
                "Services/Providers",
                "Services/Playback",
                "DesignSystem"
            ],
            resources: [
                .process("Resources/Localizable.xcstrings"),
                .copy("Resources/DemoAudio")
            ]
        ),
        .testTarget(
            name: "PrimeDonutTests",
            dependencies: ["PrimeDonutCore"],
            path: "PrimeDonutTests"
        )
    ]
)
