// swift-tools-version: 6.2
import PackageDescription

// A vertical list that calculates row layout on a background thread, so that scrolling only has to place rows.
// Depends only on UIKit and SwiftUI. The app decides what the rows are.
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
