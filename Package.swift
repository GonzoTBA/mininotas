// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MiniNotasNative",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "MiniNotasNative", targets: ["MiniNotasNative"])
    ],
    targets: [
        .executableTarget(name: "MiniNotasNative"),
        .testTarget(name: "MiniNotasNativeTests", dependencies: ["MiniNotasNative"])
    ]
)
