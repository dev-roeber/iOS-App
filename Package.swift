// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "TrackerCore", products: [.library(name: "TrackerCore", targets: ["TrackerCore"])], targets: [
    .target(name: "TrackerCore", path: "LH2GPX", exclude: ["PointQueue.swift", "TrackerModel.swift", "TrackerApp.swift", "Assets.xcassets"], sources: ["TrackerCore.swift"]),
    .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"], path: "Tests")
])
