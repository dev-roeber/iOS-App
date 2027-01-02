// swift-tools-version: 5.9
import PackageDescription
let package = Package(
    name: "TrackerCore",
    products: [.library(name: "TrackerCore", targets: ["TrackerCore"])],
    targets: [
        .target(
            name: "TrackerCore",
            path: ".",
            exclude: ["Tests"],
            // Everything that runs without iOS. The app itself is built by LH2GPX.xcodeproj.
            sources: ["LH2GPX/TrackerCore.swift", "LH2GPX/WebPairing.swift", "LH2GPX/WebLink.swift", "LH2GPX/SyncCore.swift", "LH2GPX/TrackIO.swift",
                      "LH2GPX/RecordingCore.swift", "LH2GPX/WidgetFeed.swift", "LH2GPX/RecordingSense.swift", "LH2GPX/DayBook.swift", "LH2GPX/NoticeCore.swift", "LH2GPX/TrackInsights.swift", "LH2GPX/Flight.swift", "LH2GPX/WayBook.swift", "LH2GPX/Finished.swift", "LH2GPX/MapCore.swift", "LH2GPX/LegacyTracks.swift", "LH2GPX/Follow.swift", "Shared/WidgetSnapshot.swift"]
        ),
        .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"], path: "Tests")
    ]
)
