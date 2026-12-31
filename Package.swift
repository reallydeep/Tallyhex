// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "Tallyhex",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "Tallyhex", targets: ["Tallyhex"]),
        .executable(name: "tallyhex-eval", targets: ["tallyhex-eval"])
    ],
    targets: [
        .target(name: "TallyhexCore"),
        .target(name: "TallyhexBenchmark", dependencies: ["TallyhexCore"]),
        .executableTarget(name: "Tallyhex", dependencies: ["TallyhexCore"]),
        .executableTarget(name: "tallyhex-eval", dependencies: ["TallyhexCore", "TallyhexBenchmark"]),
        .testTarget(name: "TallyhexCoreTests", dependencies: ["TallyhexCore", "TallyhexBenchmark"])
    ]
)
