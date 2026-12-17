// swift-tools-version:5.10
import PackageDescription

// FadioCore : l'API, la file hors ligne et les modèles.
// FadioFeatures : la logique des écrans (modèles de vue @Observable, règles, calculs d'affichage),
// sans SwiftUI ni UIKit, pour qu'elle se teste aussi sous Linux.
let package = Package(
    name: "FadioCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "FadioCore", targets: ["FadioCore"]),
        .library(name: "FadioFeatures", targets: ["FadioFeatures"]),
    ],
    targets: [
        .target(name: "FadioCore"),
        .target(name: "FadioFeatures", dependencies: ["FadioCore"]),
        .testTarget(name: "FadioCoreTests", dependencies: ["FadioCore"]),
        .testTarget(name: "FadioFeaturesTests", dependencies: ["FadioFeatures", "FadioCore"]),
    ]
)
