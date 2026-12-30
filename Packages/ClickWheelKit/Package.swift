// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ClickWheelKit",
    platforms: [.iOS("26.0"), .macOS(.v14)],
    products: [
        .library(name: "ClickWheelUI", targets: ["ClickWheelUI"]),
        .library(name: "ClickWheelCore", targets: ["ClickWheelCore"])
    ],
    targets: [
        .target(name: "ClickWheelCore"),
        .target(name: "ClickWheelUI", dependencies: ["ClickWheelCore"], resources: [.process("Artwork")]),
        .testTarget(name: "ClickWheelCoreTests", dependencies: ["ClickWheelCore"]),
        .testTarget(name: "ClickWheelUITests", dependencies: ["ClickWheelUI", "ClickWheelCore"])
    ]
)
