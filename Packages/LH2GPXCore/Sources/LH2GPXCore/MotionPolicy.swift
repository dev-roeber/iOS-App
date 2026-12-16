/// Platform-independent resolution of optional motion. System restrictions always win.
public enum MotionPreference: String, CaseIterable, Sendable {
    case automatic, expanded, balanced, minimal, off
}

public enum MotionLevel: Int, Sendable, Comparable {
    case off, minimal, balanced, expanded
    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

public enum MotionThermal: Equatable, Sendable { case nominal, fair, serious, critical }
public enum MotionKind: Equatable, Sendable { case micro, control, numeric, content, navigation, celebration, camera }

public struct MotionPolicy: Equatable, Sendable {
    public let level: MotionLevel
    public let haptics: Bool
    public let charts: Bool
    public let camera: Bool

    public init(preference: MotionPreference = .automatic, reduceMotion: Bool = false,
                active: Bool = true, lowPower: Bool = false, respectLowPower: Bool = true,
                thermal: MotionThermal = .nominal, busy: Bool = false, memoryPressure: Bool = false,
                hapticsEnabled: Bool = true, chartsEnabled: Bool = true, cameraEnabled: Bool = true) {
        var level: MotionLevel = switch preference {
        case .automatic, .balanced: .balanced
        case .expanded: .expanded
        case .minimal: .minimal
        case .off: .off
        }
        if thermal == .fair && preference == .automatic { level = min(level, .minimal) }
        if reduceMotion || (lowPower && respectLowPower) || thermal == .serious || busy || memoryPressure {
            level = min(level, .minimal)
        }
        if !active || thermal == .critical { level = .off }
        self.level = level
        haptics = active && !busy && thermal != .critical && hapticsEnabled
        charts = level >= .balanced && chartsEnabled
        camera = level >= .balanced && cameraEnabled
    }

    /// Minimal mode allows only short non-spatial fades/control feedback; callers must
    /// use opacity for content and avoid movement for navigation/numeric/camera.
    public func duration(for kind: MotionKind) -> Double? {
        guard level != .off else { return nil }
        if kind == .camera && !camera { return nil }
        if level == .minimal {
            switch kind {
            case .micro, .control, .content: return 0.12
            default: return nil
            }
        }
        let duration: Double = switch kind {
        case .micro: 0.12
        case .control: 0.18
        case .numeric: 0.25
        case .content: 0.35
        case .navigation: 0.40
        case .celebration: 0.60
        case .camera: 0.90
        }
        return level == .expanded ? duration : min(duration, 0.40)
    }
}
