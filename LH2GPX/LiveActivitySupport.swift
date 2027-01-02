import ActivityKit
import Foundation
import UIKit

/// Shows the running recording on the Lock Screen and in the Dynamic Island.
@MainActor
enum LiveActivityBridge {
    typealias State = RecordingAttributes.ContentState
    private static var current: Activity<RecordingAttributes>?
    /// The person swiped the activity of this recording away: do not bring it back.
    private static var dismissed: UUID?

    /// Updates the activity of this recording. If there is none it is started, which iOS allows only in the foreground.
    static func show(recording: UUID, startedAt: Date, state: State, alert: String? = nil, detail: String? = nil) {
        if current?.attributes.recording != recording { adopt(recording) }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(300), relevanceScore: 100)
        if let activity = current, activity.activityState == .active || activity.activityState == .stale {
            let notice = alert.map { title in
                AlertConfiguration(title: "\(title)", body: "\(detail ?? state.lastSplit.map { LHFormat.duration($0) } ?? "")", sound: .default)
            }
            Task { await activity.update(content, alertConfiguration: notice) }
            return
        }
        guard dismissed != recording, UIApplication.shared.applicationState != .background,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        // Also the way back after the eight hours that iOS allows for one activity.
        endAll(except: nil)
        current = try? Activity.request(attributes: RecordingAttributes(recording: recording, startedAt: startedAt), content: content)
        watch()
    }

    /// After a restart of the app the activity from before is still there and continues.
    private static func adopt(_ recording: UUID) {
        current = Activity<RecordingAttributes>.activities.first {
            $0.attributes.recording == recording && ($0.activityState == .active || $0.activityState == .stale)
        }
        endAll(except: current?.id)
        watch()
    }

    private static func watch() {
        guard let activity = current else { return }
        Task {
            for await state in activity.activityStateUpdates where state == .dismissed {
                if current?.id == activity.id { dismissed = activity.attributes.recording }
            }
        }
    }

    /// The result stays on the Lock Screen for a quarter of an hour.
    static func finish(_ state: State) {
        guard let activity = current else { return }
        current = nil
        var last = state
        last.finished = last.finished ?? Date()
        let content = ActivityContent(state: last, staleDate: nil)
        Task { await activity.end(content, dismissalPolicy: .after(Date().addingTimeInterval(900))) }
    }

    /// Removes what a recording left behind that no longer runs.
    static func endAll(except kept: String? = nil) {
        for old in Activity<RecordingAttributes>.activities where old.id != kept {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }
}
