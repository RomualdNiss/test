// swift-tools-version:5.10
import PackageDescription

// Le cœur de Fadio, sans interface : il compile et se teste aussi sous Linux (CI rapide).
let package = Package(
    name: "FadioCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FadioCore", targets: ["FadioCore"]),
    ],
    targets: [
        .target(name: "FadioCore"),
        .testTarget(name: "FadioCoreTests", dependencies: ["FadioCore"]),
    ]
)
