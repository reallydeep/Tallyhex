// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PromptLens",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "PromptLens", targets: ["PromptLens"]),
        .executable(name: "promptlens-eval", targets: ["promptlens-eval"])
    ],
    targets: [
        .target(name: "PromptLensCore"),
        .executableTarget(name: "PromptLens", dependencies: ["PromptLensCore"]),
        .executableTarget(name: "promptlens-eval", dependencies: ["PromptLensCore"]),
        .testTarget(name: "PromptLensCoreTests", dependencies: ["PromptLensCore"])
    ]
)
