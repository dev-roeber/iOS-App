import Foundation

/// Höhen- und Tempoprofil eines Weges, für Diagramme vorbereitet.
public enum TrackProfile {
    public struct ElevationSample: Equatable, Sendable {
        /// Strecke seit Beginn in Metern.
        public var distance: Double
        public var elevation: Double

        public init(distance: Double, elevation: Double) {
            self.distance = distance
            self.elevation = elevation
        }
    }

    public struct SpeedSample: Equatable, Sendable {
        public var time: Date
        /// Meter pro Sekunde.
        public var speed: Double

        public init(time: Date, speed: Double) {
            self.time = time
            self.speed = speed
        }
    }

    /// Höhe über der zurückgelegten Strecke. Punkte ohne Höhe zählen für die Strecke mit.
    /// Höchstens `maxSamples` Werte, damit Diagramme flüssig bleiben.
    public static func elevation(_ points: [TrackPoint], maxSamples: Int = 300) -> [ElevationSample] {
        var samples: [ElevationSample] = []
        var distance = 0.0
        var previous: TrackPoint?
        for point in points {
            guard point.isValid else { previous = nil; continue }
            if let previous {
                let segment = TrackStats.distance(previous, point)
                if segment.isFinite { distance += segment }
            }
            previous = point
            if let elevation = point.elevation, elevation.isFinite {
                samples.append(ElevationSample(distance: distance, elevation: elevation))
            }
        }
        return downsample(samples, to: maxSamples)
    }

    /// Geschwindigkeit über die Zeit, geglättet über `window` Abschnitte.
    /// Abschnitte ohne Zeit oder mit Sprüngen über 300 km/h werden übersprungen.
    public static func speed(_ points: [TrackPoint], window: Int = 5, maxSamples: Int = 300) -> [SpeedSample] {
        var raw: [(time: Date, distance: Double, seconds: Double)] = []
        for (a, b) in zip(points, points.dropFirst()) {
            guard a.isValid, b.isValid, let ta = a.timestamp, let tb = b.timestamp,
                  ta.timeIntervalSinceReferenceDate.isFinite, tb.timeIntervalSinceReferenceDate.isFinite else { continue }
            let seconds = tb.timeIntervalSince(ta)
            guard seconds.isFinite, seconds > 0, seconds <= 300 else { continue }
            let meters = TrackStats.distance(a, b)
            guard meters.isFinite, meters / seconds < 84 else { continue }
            raw.append((tb, meters, seconds))
        }
        guard !raw.isEmpty else { return [] }
        let size = max(1, window)
        var samples: [SpeedSample] = []
        samples.reserveCapacity(raw.count)
        for index in raw.indices {
            let lower = max(0, index - size / 2)
            let upper = min(raw.count - 1, index + size / 2)
            let slice = raw[lower...upper]
            let meters = slice.reduce(0) { $0 + $1.distance }
            let seconds = slice.reduce(0) { $0 + $1.seconds }
            samples.append(SpeedSample(time: raw[index].time, speed: meters / seconds))
        }
        return downsample(samples, to: maxSamples)
    }

    /// Anstieg und Abstieg in Metern. Schwankungen unter `threshold` werden ignoriert,
    /// damit GPS-Rauschen die Summen nicht aufbläht.
    public static func ascentDescent(_ points: [TrackPoint], threshold: Double = 3) -> (ascent: Double, descent: Double) {
        var ascent = 0.0, descent = 0.0
        var reference: Double?
        for elevation in points.filter(\.isValid).compactMap(\.elevation) where elevation.isFinite {
            guard let base = reference else {
                reference = elevation
                continue
            }
            let delta = elevation - base
            if delta >= threshold {
                ascent += delta
                reference = elevation
            } else if delta <= -threshold {
                descent -= delta
                reference = elevation
            }
        }
        return (ascent, descent)
    }

    /// Gleichmäßige Auswahl, erster und letzter Wert bleiben erhalten.
    static func downsample<T>(_ values: [T], to maxCount: Int) -> [T] {
        guard maxCount > 0 else { return [] }
        guard values.count > maxCount else { return values }
        if maxCount == 1 { return Array(values.prefix(1)) }
        let step = Double(values.count - 1) / Double(maxCount - 1)
        return (0..<maxCount).map { values[Int((Double($0) * step).rounded())] }
    }
}
