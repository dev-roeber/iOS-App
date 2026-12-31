import CoreMotion
import Foundation

/// Reports of the motion coprocessor. It works anyway, so asking it costs hardly any battery.
@MainActor
final class MotionWatcher {
    private let manager = CMMotionActivityManager()
    private(set) var running = false

    static var available: Bool { CMMotionActivityManager.isActivityAvailable() }
    static var denied: Bool { [.denied, .restricted].contains(CMMotionActivityManager.authorizationStatus()) }
    static var asked: Bool { CMMotionActivityManager.authorizationStatus() != .notDetermined }

    /// The first call shows the question of iOS.
    func start(_ report: @escaping @MainActor (MotionSample) -> Void) {
        guard !running, Self.available, !Self.denied else { return }
        running = true
        manager.startActivityUpdates(to: .main) { activity in
            guard let activity else { return }
            let sample = Self.sample(activity)
            MainActor.assumeIsolated { report(sample) }
        }
    }

    func stop() {
        guard running else { return }
        running = false
        manager.stopActivityUpdates()
    }

    /// What iOS noted while the app was not running.
    func history(from: Date, to: Date) async -> [MotionSample] {
        guard Self.available, Self.asked, !Self.denied else { return [] }
        return await withCheckedContinuation { done in
            manager.queryActivityStarting(from: from, to: to, to: .main) { list, _ in
                done.resume(returning: (list ?? []).map(Self.sample))
            }
        }
    }

    /// Asks for the permission without starting a recording.
    func ask() {
        guard Self.available, !Self.asked else { return }
        manager.queryActivityStarting(from: Date().addingTimeInterval(-60), to: Date(), to: .main) { _, _ in }
    }

    nonisolated private static func sample(_ activity: CMMotionActivity) -> MotionSample {
        let mode: TravelMode? = activity.automotive ? .vehicle : activity.cycling ? .cycling
            : activity.running ? .running : activity.walking ? .walking : nil
        return MotionSample(time: activity.startDate, mode: mode, still: activity.stationary, confident: activity.confidence != .low)
    }
}
