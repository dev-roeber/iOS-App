import Foundation
#if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
import ActivityKit

@available(iOS 16.2, *)
struct LH2GPXRecordingAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var distanceMetres: Double
        var durationSeconds: Int
        var pointCount: Int
        var liveActive: Bool
        var profileTitle: String
    }

    var startedAt: Date
}
#endif

@MainActor
enum LiveActivityBridge {
    #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
    @available(iOS 16.2, *)
    private static var currentActivity: Activity<LH2GPXRecordingAttributes>?
    #endif

    static func start(profileTitle: String, liveActive: Bool) {
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        guard #available(iOS 16.2, *), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        end()
        // Left over from a process that iOS ended.
        for old in Activity<LH2GPXRecordingAttributes>.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
        let attrs = LH2GPXRecordingAttributes(startedAt: Date())
        let state = LH2GPXRecordingAttributes.ContentState(
            distanceMetres: 0,
            durationSeconds: 0,
            pointCount: 0,
            liveActive: liveActive,
            profileTitle: profileTitle
        )
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
        currentActivity = try? Activity.request(attributes: attrs, content: content, pushType: nil)
        #endif
    }

    static func update(distanceMetres: Double, durationSeconds: Int, pointCount: Int, liveActive: Bool, profileTitle: String) {
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        guard #available(iOS 16.2, *), let activity = currentActivity else { return }
        let state = LH2GPXRecordingAttributes.ContentState(
            distanceMetres: distanceMetres,
            durationSeconds: durationSeconds,
            pointCount: pointCount,
            liveActive: liveActive,
            profileTitle: profileTitle
        )
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300))
        Task { await activity.update(content) }
        #endif
    }

    static func end() {
        #if canImport(ActivityKit) && !targetEnvironment(macCatalyst)
        guard #available(iOS 16.2, *), let activity = currentActivity else { return }
        currentActivity = nil
        Task { await activity.end(nil, dismissalPolicy: .immediate) }
        #endif
    }
}
