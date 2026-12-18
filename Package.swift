// swift-tools-version: 5.9
import PackageDescription
let package = Package(name: "TrackerCore", products: [.library(name: "TrackerCore", targets: ["TrackerCore"])], targets: [
    .target(name: "TrackerCore", path: "LH2GPX", exclude: ["WebPairingView.swift", "PointQueue.swift", "TrackerModel.swift", "TrackerApp.swift", "Assets.xcassets"], sources: ["TrackerCore.swift", "WebPairing.swift", "SyncCore.swift"]),
    .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"], path: "Tests")
])
