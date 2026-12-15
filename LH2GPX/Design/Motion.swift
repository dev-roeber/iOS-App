import Combine
import LH2GPXCore
import SwiftUI
import UIKit

enum MotionKeys {
    static let preference = "motion.preference"
    static let haptics = "motion.haptics"
    static let charts = "motion.charts"
    static let camera = "motion.camera"
    static let respectLowPower = "motion.respectLowPower"
}

extension EnvironmentValues {
    @Entry var motionPolicy = MotionPolicy()
}

extension MotionPolicy {
    /// A nil animation makes the state change immediately, without delaying work.
    func animation(_ kind: MotionKind) -> Animation? {
        guard let duration = duration(for: kind) else { return nil }
        if level == .minimal || kind == .content || kind == .micro {
            return .easeInOut(duration: duration)
        }
        return .smooth(duration: duration)
    }
}

/// One scene-level observer. No timers, frame callbacks, database reads or GPU polling.
struct MotionEnvironment: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityPrefersCrossFadeTransitions) private var crossFade
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MotionKeys.preference) private var preference = MotionPreference.automatic
    @AppStorage(MotionKeys.haptics) private var haptics = true
    @AppStorage(MotionKeys.charts) private var charts = true
    @AppStorage(MotionKeys.camera) private var camera = true
    @AppStorage(MotionKeys.respectLowPower) private var respectLowPower = true
    @State private var lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @State private var thermal = ProcessInfo.processInfo.thermalState
    @State private var memoryPressure = false

    private var policy: MotionPolicy {
        let state: MotionThermal = switch thermal {
        case .nominal: .nominal
        case .fair: .fair
        case .serious: .serious
        case .critical: .critical
        @unknown default: .serious
        }
        return MotionPolicy(preference: preference, reduceMotion: reduceMotion || crossFade,
                            active: scenePhase == .active, lowPower: lowPower, respectLowPower: respectLowPower,
                            thermal: state, busy: ImportCoordinator.shared.busy || ImportCoordinator.shared.benchmarkRunning,
                            memoryPressure: memoryPressure, hapticsEnabled: haptics, chartsEnabled: charts, cameraEnabled: camera)
    }

    func body(content: Content) -> some View {
        content.environment(\.motionPolicy, policy)
            .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange).receive(on: RunLoop.main)) { _ in
                lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
            .onReceive(NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification).receive(on: RunLoop.main)) { _ in
                thermal = ProcessInfo.processInfo.thermalState
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification).receive(on: RunLoop.main)) { _ in
                memoryPressure = true
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                    thermal = ProcessInfo.processInfo.thermalState
                    memoryPressure = false
                }
            }
    }
}

extension View {
    /// Keep haptics separate from motion intensity; only fire on a real trigger change.
    func motionFeedback<T: Equatable>(_ feedback: SensoryFeedback, trigger: T,
                                      enabled: Bool, condition: @escaping (T, T) -> Bool = { _, _ in true }) -> some View {
        sensoryFeedback(feedback, trigger: trigger) { old, new in
            enabled && condition(old, new)
        }
    }
}
