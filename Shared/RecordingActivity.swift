import ActivityKit
import Foundation

/// Live Activity of a running recording: Lock Screen, Dynamic Island, Apple Watch and CarPlay.
struct RecordingAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var distance = 0.0
        var points = 0
        var ascent = 0.0
        /// Metres per second and metres; nil while unknown.
        var speed: Double?
        var altitude: Double?
        var live = false
        /// Live points not confirmed by the server yet.
        var waiting = 0
        var profile = ""
        var miles = false
        var searching = false
        /// See RouteShape. Kept small: iOS allows 4 KB for the whole activity.
        var route: [Double] = []
        var finished: Date?
        /// Optional, so that an activity started by an older version can still be read.
        var pausedAt: Date?
        var pausedSeconds: Double?
    }

    let recording: UUID
    let startedAt: Date
}
