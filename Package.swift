// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PromptLens",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PromptLens", targets: ["PromptLens"])
    ],
    dependencies: [
        // Lightweight SQLite wrapper — no heavy ORMs
        .package(url: "https://github.com/stephencelis/SQLite.swift.git", from: "0.15.3")
    ],
    targets: [
        .executableTarget(
            name: "PromptLens",
            dependencies: [
                .product(name: "SQLite", package: "SQLite.swift")
            ],
            path: "Sources/PromptLens",
            resources: [.process("Resources")]
        ),
    ]
)
