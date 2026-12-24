// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Saidclean",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "Saidclean", targets: ["Saidclean"]),
        .library(name: "DictationCore", targets: ["DictationCore"]),
    ],
    targets: [
        // All app logic. Feature folders (Speech, Overlay, Hotkey, Paste,
        // PostProcessing, Keychain, History, Settings) are added as features land.
        .target(name: "DictationCore"),
        // Thin entry point: starts the app and nothing else.
        .executableTarget(
            name: "Saidclean",
            dependencies: ["DictationCore"]
        ),
        .testTarget(
            name: "DictationCoreTests",
            dependencies: ["DictationCore"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
