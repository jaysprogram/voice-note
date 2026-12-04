// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceNote",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "VoiceNote",
            path: "VoiceNote",
            swiftSettings: [.swiftLanguageMode(.v5)]
        )
    ]
)
