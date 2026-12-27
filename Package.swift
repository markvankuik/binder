// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Binder",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "BinderCore"),
        .executableTarget(name: "Binder", dependencies: ["BinderCore"]),
        .testTarget(name: "BinderCoreTests", dependencies: ["BinderCore"]),
    ],
    swiftLanguageModes: [.v5]
)
