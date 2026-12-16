import Charts
import LH2GPXCore
import SwiftUI

/// Höhen- und Tempoprofil der echten Wege eines Tages (aufgezeichnet oder GPX).
struct DayProfileCard: View {
    let tracks: [Track]
    @State private var profile: Profile?
    @State private var failed = false
    @State private var retry = 0
    @State private var selection: Kind = .elevation
    private struct ProfileKey: Equatable {
        let id: String
        let points: Int
        let start: Date?
        let end: Date?
        let retry: Int
    }

    enum Kind: String, CaseIterable, Identifiable {
        case elevation, speed
        var id: String { rawValue }
    }

    nonisolated struct Profile: Sendable {
        var elevation: [TrackProfile.ElevationSample]
        var speed: [TrackProfile.SpeedSample]
        var ascent: Double
        var descent: Double
        var maxSpeed: Double?
        var movingTime: TimeInterval?
    }

    var body: some View {
        Group {
            if failed {
                VStack(alignment:.leading,spacing:8) {
                    Label("Profil konnte nicht gelesen werden",systemImage:"exclamationmark.triangle")
                    Button("Erneut versuchen") { retry += 1 }.buttonStyle(.glass)
                }.frame(maxWidth:.infinity,alignment:.leading).cardStyle()
            } else if let profile, !(profile.elevation.isEmpty && profile.speed.isEmpty) {
                VStack(alignment: .leading, spacing: Theme.Spacing.m) {
                    HStack(spacing: Theme.Spacing.xl) {
                        if !profile.elevation.isEmpty {
                            StatValue(title: "Anstieg", value: Formatting.elevation(profile.ascent))
                            StatValue(title: "Abstieg", value: Formatting.elevation(profile.descent))
                        }
                        if let maxSpeed = profile.maxSpeed {
                            StatValue(title: "Max. Profiltempo", value: Formatting.speed(maxSpeed))
                        }
                        Spacer(minLength: 0)
                    }

                    if !profile.elevation.isEmpty && !profile.speed.isEmpty {
                        Picker("Profil", selection: $selection) {
                            Text("Höhe").tag(Kind.elevation)
                            Text("Tempo").tag(Kind.speed)
                        }
                        .pickerStyle(.segmented)
                    }

                    if selection == .elevation && !profile.elevation.isEmpty || profile.speed.isEmpty {
                        elevationChart(profile.elevation)
                    } else {
                        speedChart(profile.speed)
                    }
                }
                .cardStyle()
            }
        }
        .task(id: tracks.map { ProfileKey(id: String(describing: $0.persistentModelID), points: $0.pointCount, start: $0.startDate, end: $0.endDate,retry:retry) }) {
            profile = nil; failed = false
            let blobs = tracks.sorted { ($0.startDate ?? .distantPast) < ($1.startDate ?? .distantPast) }.compactMap(\.pointData)
            let worker = Task.detached(priority: .utility) { try Self.compute(blobs) }
            do {
                let result = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
                try Task.checkCancellation()
                profile = result
            } catch { if !Task.isCancelled { failed = true } }
        }
    }

    private func elevationChart(_ samples: [TrackProfile.ElevationSample]) -> some View {
        Chart(Array(samples.enumerated()), id: \.offset) { item in
            AreaMark(
                x: .value("Strecke", Formatting.distanceValue(item.element.distance)),
                yStart: .value("Basis", lowest(samples)),
                yEnd: .value("Höhe", Formatting.elevationValue(item.element.elevation))
            )
            .foregroundStyle(.linearGradient(colors: [Theme.contour.opacity(0.5), Theme.contour.opacity(0.05)], startPoint: .top, endPoint: .bottom))
            LineMark(x: .value("Strecke", Formatting.distanceValue(item.element.distance)), y: .value("Höhe", Formatting.elevationValue(item.element.elevation)))
                .foregroundStyle(Theme.accent)
                .lineStyle(StrokeStyle(lineWidth: 2))
        }
        .chartYScale(domain: lowest(samples)...highest(samples))
        .chartXAxisLabel(Formatting.distanceUnitSymbol)
        .chartYAxisLabel(Formatting.elevationUnitSymbol)
        .frame(height: 160)
        .accessibilityLabel(Text("Höhenprofil"))
    }

    private func speedChart(_ samples: [TrackProfile.SpeedSample]) -> some View {
        Chart(Array(samples.enumerated()), id: \.offset) { item in
            LineMark(x: .value("Zeit", item.element.time), y: .value("Tempo", Formatting.speedValue(item.element.speed)))
                .interpolationMethod(.monotone)
                .foregroundStyle(Theme.accent)
        }
        .chartYAxisLabel(Formatting.speedUnitSymbol)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
        .frame(height: 160)
        .accessibilityLabel(Text("Tempoprofil"))
    }

    private func lowest(_ samples: [TrackProfile.ElevationSample]) -> Double {
        Formatting.elevationValue((samples.map(\.elevation).min() ?? 0) - 10)
    }

    private func highest(_ samples: [TrackProfile.ElevationSample]) -> Double {
        Formatting.elevationValue((samples.map(\.elevation).max() ?? 100) + 10)
    }

    /// Decode one stored blob at a time outside the UI actor. Bound the total
    /// chart size even when a day contains many independent tracks.
    private nonisolated static func compute(_ blobs: [Data]) throws -> Profile {
        var elevation: [TrackProfile.ElevationSample] = []
        var speed: [TrackProfile.SpeedSample] = []
        var ascent = 0.0, descent = 0.0, offset = 0.0
        for blob in blobs {
            try Task.checkCancellation()
            let points = try PointCodec.decode(blob)
            guard points.count > 1 else { continue }
            let samples = TrackProfile.elevation(points, maxSamples: 200)
            elevation += samples.map { .init(distance: $0.distance + offset, elevation: $0.elevation) }
            let distance = TrackStats.totalDistance(points)
            if distance.isFinite { offset += distance }
            speed += TrackProfile.speed(points, maxSamples: 200)
            let climb = TrackProfile.ascentDescent(points)
            ascent += climb.ascent; descent += climb.descent
        }
        func bounded<T>(_ samples: [T]) -> [T] {
            guard samples.count > 600 else { return samples }
            return (0..<600).map { samples[Int(Double($0) * Double(samples.count - 1) / 599)] }
        }
        speed.sort { $0.time < $1.time }
        return Profile(elevation: bounded(elevation), speed: bounded(speed), ascent: ascent, descent: descent,
                       maxSpeed: speed.map(\.speed).max(), movingTime: nil)
    }

}

/// Zeitleiste: Wege und Aufenthalte des Tages in zeitlicher Reihenfolge.
struct DayTimelineCard: View {
    let day: Day

    private enum Entry: Identifiable {
        case track(Track)
        case visit(Visit)

        var id: String {
            switch self {
            case .track(let track): "t\(track.persistentModelID.hashValue)"
            case .visit(let visit): "v\(visit.persistentModelID.hashValue)"
            }
        }

        var start: Date {
            switch self {
            case .track(let track): track.startDate ?? .distantFuture
            case .visit(let visit): visit.startDate ?? .distantFuture
            }
        }
    }

    private var entries: [Entry] {
        (day.displayTracks.map(Entry.track) + (day.visits ?? []).map(Entry.visit)).sorted { $0.start < $1.start }
    }

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Text("Zeitleiste")
                    .font(.display(.subheadline))
                    .foregroundStyle(Theme.ink)
                    .padding(.bottom, Theme.Spacing.m)
                ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                    row(entry, isLast: index == entries.count - 1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardStyle()
        }
    }

    @ViewBuilder
    private func row(_ entry: Entry, isLast: Bool) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.m) {
            VStack(spacing: 0) {
                Image(systemName: symbol(entry))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isVisit(entry) ? Theme.onAccent : Theme.accent)
                    .frame(width: 28, height: 28)
                    .background(isVisit(entry) ? Theme.accent : Theme.accentSoft, in: .circle)
                if !isLast {
                    Rectangle().fill(Theme.line).frame(width: 2).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title(entry))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                Text(subtitle(entry))
                    .font(.caption)
                    .foregroundStyle(Theme.ink2)
                    .monospacedDigit()
            }
            .padding(.bottom, isLast ? 0 : Theme.Spacing.m)
            Spacer(minLength: 0)
        }
    }

    private func isVisit(_ entry: Entry) -> Bool {
        if case .visit = entry { true } else { false }
    }

    private func symbol(_ entry: Entry) -> String {
        switch entry {
        case .track(let track): track.source == .recording && track.activityType == nil ? "record.circle" : ActivityName.symbol(for: track.activityType)
        case .visit: "mappin"
        }
    }

    private func title(_ entry: Entry) -> String {
        switch entry {
        case .track(let track): track.activityType != nil ? ActivityName.display(for: track.activityType) : track.name
        case .visit(let visit): visit.name ?? String(localized: "Unbekannter Ort")
        }
    }

    private func subtitle(_ entry: Entry) -> String {
        let (start, end): (Date?, Date?) = switch entry {
        case .track(let track): (track.startDate, track.endDate)
        case .visit(let visit): (visit.startDate, visit.endDate)
        }
        var parts: [String] = []
        if let start {
            var time = start.formatted(date: .omitted, time: .shortened)
            if let end { time += " – " + end.formatted(date: .omitted, time: .shortened) }
            parts.append(time)
        }
        if let duration = Formatting.duration(from: start, to: end) { parts.append(duration) }
        if case .track(let track) = entry { parts.append(Formatting.distance(track.distanceMeters)) }
        return parts.joined(separator: " · ")
    }
}
