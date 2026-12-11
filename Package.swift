// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZhuJuTingXie",
    defaultLocalization: "zh-Hans",
    platforms: [
        .macOS("26.0")
    ],
    products: [
        .executable(name: "ZhuJuTingXie", targets: ["ZhuJuTingXie"])
    ],
    targets: [
        .target(
            name: "DictationCore",
            path: "Sources/DictationCore"
        ),
        .executableTarget(
            name: "ZhuJuTingXie",
            dependencies: ["DictationCore"],
            path: "Sources/ZhuJuTingXie"
        ),
        .testTarget(
            name: "DictationCoreTests",
            dependencies: ["DictationCore"],
            path: "Tests/DictationCoreTests"
        )
    ],
    swiftLanguageModes: [.v5]
)
