// swift-tools-version: 6.2
import PackageDescription

// A data source for UICollectionView that calculates the layout inside cells on a background thread,
// so that scrolling only has to place views. Depends only on UIKit and SwiftUI.
let package = Package(
    name: "Hitchless",
    platforms: [
        .iOS(.v18)
    ],
    products: [
        .library(name: "Hitchless", targets: ["Hitchless"])
    ],
    targets: [
        .target(name: "Hitchless"),
        .testTarget(name: "HitchlessTests", dependencies: ["Hitchless"])
    ]
)
