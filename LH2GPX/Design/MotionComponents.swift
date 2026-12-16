import LH2GPXCore
import SwiftUI

/// Only the pressed label changes; no animation on its parent list or map.
struct MotionPressStyle: ButtonStyle {
    @Environment(\.motionPolicy) private var motion
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && enabled
        configuration.label
            .opacity(!enabled ? 0.55 : pressed ? 0.82 : 1)
            .scaleEffect(pressed && motion.level >= .balanced ? 0.97 : 1)
            .animation(motion.animation(.micro), value: pressed)
    }
}

extension View {
    /// Symbol replacement remains local to the icon, never to its containing row.
    func motionSymbol<T: Equatable>(_ value: T, policy: MotionPolicy) -> some View {
        contentTransition(policy.level >= .balanced ? .symbolEffect(.replace) : .identity)
            .animation(policy.animation(.numeric), value: value)
    }
}

/// Indeterminate state, not an invented progress value. No custom animation loop.
struct MotionLoadingLabel: View {
    @Environment(\.motionPolicy) private var motion
    let title: LocalizedStringKey

    var body: some View {
        HStack(spacing: Theme.Spacing.s) {
            if motion.level >= .balanced {
                ProgressView().accessibilityHidden(true)
            } else {
                Image(systemName: "hourglass").accessibilityHidden(true)
            }
            Text(title)
                .foregroundStyle(Theme.ink2)
                .font(.subheadline)
        }
        .accessibilityElement(children: .combine)
    }
}
