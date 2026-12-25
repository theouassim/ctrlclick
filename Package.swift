// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ctrlclick",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CtrlClickCore"),
        .executableTarget(name: "ctrlclick", dependencies: ["CtrlClickCore"]),
        .testTarget(name: "CtrlClickCoreTests", dependencies: ["CtrlClickCore"]),
    ],
    swiftLanguageModes: [.v5]
)
