// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "ExactWhisperParakeet",
    platforms: [.macOS("26.0")],
    products: [.executable(name: "exactwhisper-parakeet", targets: ["ParakeetPlugin"])],
    dependencies: [
        .package(
            url: "https://github.com/FluidInference/FluidAudio.git",
            revision: "0b1f46289fe27d95b5e66ad8be46e64f5ee02ae7", // v0.17.5
            traits: [] // ASR only; do not link the optional prebuilt NeMo text processor.
        )
    ],
    targets: [
        .executableTarget(name: "ParakeetPlugin", dependencies: [.product(name: "FluidAudio", package: "FluidAudio")])
    ]
)
