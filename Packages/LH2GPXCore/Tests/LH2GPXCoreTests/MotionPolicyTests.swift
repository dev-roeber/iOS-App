import Testing
import LH2GPXCore

@Test func motionPreferenceDefaults() {
    #expect(MotionPolicy().level == .balanced)
    #expect(MotionPolicy(preference: .expanded).duration(for: .camera) == 0.9)
    #expect(MotionPolicy(preference: .off).duration(for: .content) == nil)
    #expect(MotionPolicy(preference: .off).haptics)
    #expect(!MotionPolicy(hapticsEnabled: false).haptics)
    #expect(!MotionPolicy(chartsEnabled: false).charts)
    #expect(!MotionPolicy(cameraEnabled: false).camera)
    #expect(MotionPolicy(cameraEnabled: false).duration(for: .camera) == nil)
}

@Test func motionRestrictionsWinOverEveryPreference() {
    for preference in MotionPreference.allCases {
        let reduced = MotionPolicy(preference: preference, reduceMotion: true)
        #expect(reduced.level <= .minimal)
        #expect(!reduced.camera && !reduced.charts)
        #expect(reduced.duration(for: .navigation) == nil)
        #expect(reduced.duration(for: .numeric) == nil)
        #expect(MotionPolicy(preference: preference, thermal: .serious).level <= .minimal)
        #expect(MotionPolicy(preference: preference, memoryPressure: true).level <= .minimal)
        let busy = MotionPolicy(preference: preference, busy: true)
        #expect(busy.level <= .minimal && !busy.haptics)
        let background = MotionPolicy(preference: preference, active: false)
        #expect(background.level == .off && !background.haptics)
        let critical = MotionPolicy(preference: preference, thermal: .critical)
        #expect(critical.level == .off && !critical.haptics)
    }
}

@Test func motionPowerAndThermalRules() {
    #expect(MotionPolicy(lowPower: true).level == .minimal)
    #expect(MotionPolicy(lowPower: true, respectLowPower: false).level == .balanced)
    #expect(MotionPolicy(lowPower: true, respectLowPower: false, reduceMotion: true).level == .minimal)
    #expect(MotionPolicy(thermal: .fair).level == .minimal)
    #expect(MotionPolicy(preference: .expanded, thermal: .fair).level == .expanded)
    #expect(MotionPolicy(preference: .minimal).duration(for: .content) == 0.12)
    #expect(MotionPolicy(preference: .minimal).duration(for: .celebration) == nil)
}
