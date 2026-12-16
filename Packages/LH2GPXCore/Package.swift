// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "LH2GPXCore",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "LH2GPXCore", targets: ["LH2GPXCore"]),
    ],
    targets: [
        .target(name: "CZip", linkerSettings: [.linkedLibrary("z")]),
        .target(name: "LH2GPXCore", dependencies: ["CZip"], resources: [.copy("Borders")]),
        .testTarget(name: "LH2GPXCoreTests", dependencies: ["LH2GPXCore"]),
    ]
)
