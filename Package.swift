// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "A1Voice",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "A1Voice", targets: ["A1Voice"]),
        .executable(name: "a1-bench", targets: ["A1Bench"]),
        .executable(name: "a1-eval", targets: ["A1Eval"])
    ],
    dependencies: [
        .package(url: "https://github.com/FluidInference/FluidAudio.git", exact: "0.17.7", traits: []),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm.git", exact: "3.31.4"),
        .package(url: "https://github.com/huggingface/swift-huggingface.git", exact: "0.9.0"),
        .package(url: "https://github.com/huggingface/swift-transformers.git", exact: "1.3.0")
    ],
    targets: [
        .executableTarget(
            name: "A1Voice",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            path: "Sources/FreeSpeech",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "A1Bench",
            path: "Sources/A1Bench"
        ),
        .executableTarget(
            name: "A1Eval",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            path: "Sources/A1Eval",
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .testTarget(
            name: "A1VoiceTests",
            dependencies: [
                "A1Voice",
                .product(name: "Tokenizers", package: "swift-transformers")
            ],
            path: "Tests/FreeSpeechTests"
        )
    ]
)
