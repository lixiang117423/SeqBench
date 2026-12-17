// swift-tools-version: 5.9
// SeqBench 原生 macOS 序列分析工作台包配置

import PackageDescription

let package = Package(
    name: "SeqBench",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "SeqBenchCore",
            targets: ["SeqBenchCore"]
        ),
        .executable(
            name: "SeqBench",
            targets: ["SeqBench"]
        )
    ],
    targets: [
        .target(
            name: "SeqBenchCore",
            path: "Sources/SeqBenchCore"
        ),
        .executableTarget(
            name: "SeqBench",
            dependencies: ["SeqBenchCore"],
            path: "Sources/SeqBench"
        ),
        .testTarget(
            name: "SeqBenchCoreTests",
            dependencies: ["SeqBenchCore"],
            path: "Tests/SeqBenchCoreTests"
        )
    ]
)
