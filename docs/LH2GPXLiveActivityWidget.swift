// Template for Xcode Widget Extension Target (File -> New -> Target -> Widget Extension -> Include Live Activity).
// Share `LH2GPX/LiveActivitySupport.swift` with the Widget Extension target so `LH2GPXRecordingAttributes` matches.
#if canImport(WidgetKit) && canImport(ActivityKit)
import ActivityKit
import SwiftUI
import WidgetKit

@available(iOS 16.2, *)
struct LH2GPXLiveActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LH2GPXRecordingAttributes.self) { context in
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(context.state.liveActive ? Color.green : Color.orange)
                            .frame(width: 8, height: 8)
                        Text(context.state.liveActive ? "LH2GPX · LIVE" : "LH2GPX · Aufnahme")
                            .font(.caption.weight(.bold))
                    }
                    Text(String(format: "%.2f km · %d Punkte", context.state.distanceMetres / 1000.0, context.state.pointCount))
                        .font(.headline.monospacedDigit())
                    Text(context.state.profileTitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(context.attributes.startedAt, style: .timer)
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .multilineTextAlignment(.trailing)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label(String(format: "%.2f km", context.state.distanceMetres / 1000.0), systemImage: "figure.walk")
                        .font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.attributes.startedAt, style: .timer)
                        .font(.headline.monospacedDigit())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        Text(context.state.liveActive ? "Live-Übertragung aktiv" : "Lokale Aufnahme")
                        Spacer()
                        Text("\(context.state.pointCount) Punkte")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            } compactLeading: {
                Image(systemName: context.state.liveActive ? "dot.radiowaves.left.and.right" : "location.fill")
                    .foregroundStyle(context.state.liveActive ? .green : .orange)
            } compactTrailing: {
                Text(String(format: "%.1f km", context.state.distanceMetres / 1000.0))
                    .font(.caption2.monospacedDigit())
            } minimal: {
                Image(systemName: "location.fill")
                    .foregroundStyle(.green)
            }
        }
    }
}
#endif
