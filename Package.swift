// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "TrackerCore",
    products: [.library(name: "TrackerCore", targets: ["TrackerCore"])],
    targets: [
        .target(
            name: "TrackerCore",
            path: "LH2GPX",
            exclude: [
                "WebPairingView.swift",
                "PointQueue.swift",
                "TrackerModel.swift",
                "TrackerApp.swift",
                "SyncModel.swift",
                "RecordingTabView.swift",
                "MapTabView.swift",
                "StatsTabView.swift",
                "AccountTabView.swift",
                "ProgressBannerView.swift",
                "LiveActivitySupport.swift",
                "RecordingIntents.swift",
                "Assets.xcassets",
                "PrivacyInfo.xcprivacy"
            ],
            sources: ["TrackerCore.swift", "WebPairing.swift", "SyncCore.swift", "TrackIO.swift", "RecordingCore.swift"]
        ),
        .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"], path: "Tests")
    ]
)
