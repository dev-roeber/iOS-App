import SwiftUI

/// Animated linear progress bar with a moving light shimmer (determinate or indeterminate).
struct AnimatedProgressBar: View {
    let fraction: Double?
    let state: ActivityProgress.State

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shimmerPhase: CGFloat = -0.6
    @State private var slideOffset: CGFloat = -0.4

    private var barColor: Color {
        switch state {
        case .running: return LHTheme.sync
        case .paused: return .orange
        case .succeeded: return .green
        case .failed: return .red
        }
    }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color(uiColor: .tertiarySystemFill))

                if let fraction {
                    let clamped = min(1.0, max(0.03, fraction))
                    Capsule()
                        .fill(barColor.gradient)
                        .frame(width: width * clamped)
                        .overlay {
                            if state == .running && !reduceMotion {
                                LinearGradient(
                                    colors: [.clear, .white.opacity(0.45), .clear],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                                .frame(width: width * 0.35)
                                .offset(x: shimmerPhase * width)
                                .clipped()
                            }
                        }
                        .clipShape(Capsule())
                        .animation(reduceMotion ? nil : .easeInOut(duration: 0.28), value: clamped)
                } else {
                    Capsule()
                        .fill(barColor.gradient)
                        .frame(width: reduceMotion ? width : width * 0.36)
                        .opacity(reduceMotion ? 0.5 : 1.0)
                        .offset(x: reduceMotion ? 0 : slideOffset * width)
                }
            }
            .clipShape(Capsule())
        }
        .frame(height: 8)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.linear(duration: 1.35).repeatForever(autoreverses: false)) {
                shimmerPhase = 1.2
            }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                slideOffset = 0.64
            }
        }
    }
}

/// Live animated equalizer bars shown while sync/transfer is actively streaming.
struct LiveSyncWaveView: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var active = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(0..<3, id: \.self) { idx in
                Capsule()
                    .fill(color)
                    .frame(width: 2.5, height: reduceMotion ? 8 : (active ? [12, 6, 10][idx] : [5, 12, 6][idx]))
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.55).repeatForever(autoreverses: true).delay(Double(idx) * 0.14),
                        value: active
                    )
            }
        }
        .frame(height: 12)
        .onAppear { active = true }
    }
}

/// Full phase-aware progress card with step pills, animated bar, live metrics and elapsed timer.
struct AnimatedProgressCard: View {
    let activity: ActivityProgress
    var onDismiss: (() -> Void)?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    private var statusColor: Color {
        switch activity.state {
        case .running: return LHTheme.sync
        case .paused: return .orange
        case .succeeded: return .green
        case .failed: return .red
        }
    }

    private var percentText: String {
        switch activity.state {
        case .succeeded: return "Fertig"
        case .failed: return "Fehler"
        case .paused: return "Pause"
        case .running:
            if let f = activity.fraction {
                return "\(Int((min(1, max(0, f)) * 100).rounded())) %"
            }
            return "Läuft"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                ZStack {
                    if (activity.state == .running || activity.state == .paused) && !reduceMotion {
                        Circle()
                            .fill(statusColor.opacity(0.22))
                            .frame(width: 30, height: 30)
                            .scaleEffect(pulse ? 1.25 : 0.9)
                            .opacity(pulse ? 0.2 : 0.85)
                    }
                    Image(systemName: activity.state == .succeeded ? "checkmark.circle.fill"
                          : (activity.state == .failed ? "exclamationmark.triangle.fill"
                             : (activity.state == .paused ? "pause.circle.fill" : activity.icon)))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(statusColor)
                }
                .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: 1) {
                    Text(activity.title)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(activity.phaseTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if activity.state == .running {
                    LiveSyncWaveView(color: statusColor)
                }

                Text(percentText)
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(statusColor)

                if let onDismiss {
                    Button(action: onDismiss) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Fortschrittsanzeige schließen")
                }
            }

            AnimatedProgressBar(fraction: activity.fraction, state: activity.state)

            if !activity.steps.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(Array(activity.steps.enumerated()), id: \.offset) { idx, label in
                            stepPill(index: idx, label: label)
                        }
                    }
                }
            }

            if !activity.detail.isEmpty {
                Text(activity.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            TimelineView(.periodic(from: .now, by: 1.0)) { context in
                let end = activity.finishedAt ?? context.date
                let elapsed = max(0, end.timeIntervalSince(activity.startedAt))
                let etaSeconds: TimeInterval? = {
                    guard activity.state == .running, let f = activity.fraction, f >= 0.04, f < 0.995, elapsed >= 1.0 else {
                        return nil
                    }
                    let rem = (elapsed / f) * (1.0 - f)
                    return rem.isFinite && rem >= 1.0 ? rem : nil
                }()
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(activity.metrics) { m in
                            metricBadge(m.label, m.value)
                        }
                        if let etaSeconds {
                            metricBadge("Restzeit", LHFormat.duration(etaSeconds))
                        }
                        if elapsed >= 1 {
                            metricBadge("Dauer", LHFormat.duration(elapsed))
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(statusColor.opacity(0.25), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true)) {
                pulse = true
            }
        }
    }

    private func stepPill(index: Int, label: String) -> some View {
        let isDone = activity.state == .succeeded || index < activity.activeStep
        let isError = activity.state == .failed && index == activity.activeStep
        let isPaused = activity.state == .paused && index == activity.activeStep
        let isActive = activity.state == .running && index == activity.activeStep

        let iconName = isDone ? "checkmark.circle.fill"
            : (isError ? "exclamationmark.circle.fill"
               : (isPaused ? "pause.circle.fill"
                  : (isActive ? "circle.inset.filled" : "circle")))
        let fg: Color = isDone ? LHTheme.accent : (isError ? LHTheme.danger : (isPaused ? .orange : (isActive ? LHTheme.sync : LHTheme.ink2)))
        let bg: Color = isDone ? LHTheme.accentSoft : (isError ? LHTheme.dangerSoft : (isPaused ? Color.orange.opacity(0.16) : (isActive ? LHTheme.sync.opacity(0.16) : LHTheme.surface2)))

        return HStack(spacing: 4) {
            Image(systemName: iconName)
                .font(.caption2)
            Text(label)
                .font(.caption2.weight((isActive || isPaused) ? .bold : .medium))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(bg, in: Capsule())
        .foregroundStyle(fg)
    }

    private func metricBadge(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: 9))
    }
}

/// Floating collapsible activity overlay positioned cleanly above the tab bar (never blocking the NavigationBar).
@MainActor
struct GlobalActivityOverlay: View {
    @EnvironmentObject private var sync: SyncModel
    @State private var expanded = false

    var body: some View {
        if let activity = sync.activity {
            Group {
                if expanded || activity.state == .failed || activity.state == .paused {
                    AnimatedProgressCard(activity: activity) {
                        withAnimation(.spring(duration: 0.25)) {
                            if activity.state == .running || activity.state == .paused {
                                expanded = false
                            } else {
                                sync.dismissActivity()
                            }
                        }
                    }
                } else {
                    Button {
                        withAnimation(.spring(duration: 0.25)) { expanded = true }
                    } label: {
                        compactPill(activity)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(activity.title), \(activity.phaseTitle)")
                    .accessibilityHint("Tippen, um Fortschrittsdetails einzublenden")
                }
            }
            .padding(.horizontal, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .animation(.spring(duration: 0.3), value: activity.id)
        }
    }

    private func compactPill(_ activity: ActivityProgress) -> some View {
        HStack(spacing: 10) {
            if activity.state == .running {
                LiveSyncWaveView(color: LHTheme.sync)
            } else if activity.state == .paused {
                Image(systemName: "pause.circle.fill")
                    .foregroundStyle(.orange)
            } else {
                Image(systemName: activity.state == .succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(activity.state == .succeeded ? .green : .red)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(activity.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
                Text(activity.phaseTitle)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if let f = activity.fraction, activity.state == .running {
                Text("\(Int((f * 100).rounded())) %")
                    .font(.caption.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(LHTheme.sync)
            }
            Image(systemName: "chevron.up")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(LHTheme.line, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

/// Live GPS upload progress strip shown on the Recording tab while live streaming or draining pending points.
@MainActor
struct LiveTransferProgressCard: View {
    @ObservedObject var model: TrackerModel

    private var total: Int { model.synced + model.liveWaiting }
    private var ratio: Double? {
        guard total > 0 else { return nil }
        if model.liveWaiting == 0 { return 1.0 }
        return Double(model.synced) / Double(total)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Live-Übertragung", systemImage: "antenna.radiowaves.left.and.right")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(model.liveWaiting > 0 ? "\(model.liveWaiting) in Warteschlange" : "Synchron")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(model.liveWaiting > 0 ? .orange : .green)
            }

            AnimatedProgressBar(
                fraction: model.liveWaiting > 0 ? ratio : 1.0,
                state: model.liveWaiting > 0 ? .running : .succeeded
            )

            Text(model.liveStatus)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 12) {
                Label("\(model.synced) bestätigt", systemImage: "checkmark.circle")
                Label("Intervall \(model.profile.liveUploadSeconds) s", systemImage: "timer")
                if let last = model.lastSync {
                    Label(last.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .monospacedDigit()
        }
        .trackerCard()
    }
}
