// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoiceNote",
    platforms: [.macOS(.v15)],
    dependencies: [
        .package(url: "https://github.com/argmaxinc/WhisperKit.git", from: "1.1.1"),
    ],
    targets: [
        .executableTarget(
            name: "VoiceNote",
            dependencies: [
                .product(name: "WhisperKit", package: "WhisperKit"),
                .product(name: "SpeakerKit", package: "WhisperKit"),
            ],
            path: "VoiceNote",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "VoiceNoteTests",
            dependencies: ["VoiceNote"],
            path: "VoiceNoteTests",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
    ]
)
