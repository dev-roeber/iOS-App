import Foundation

/// Recordings of the app up to version 1.x, which lay in one JSON file. Imported files of that version are
/// not taken over; their originals can be imported again.
enum LegacyTracks {
    private struct Payload: Decodable { let tracks: [Track] }
    private struct Track: Decodable { let id: UUID; let points: [Point] }
    private struct Point: Decodable {
        let latitude, longitude: Double
        let timestamp: Date
        let horizontalAccuracyM: Double?
        let altitudeM: Double?
    }

    static func file(in support: URL) -> URL {
        support.appendingPathComponent("LocationHistory2GPX/RecordedTracks/recorded_live_tracks.json")
    }

    static func read(_ data: Data) throws -> [(id: UUID, fixes: [SyncFix])] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(Payload.self, from: data).tracks.compactMap { track in
            var fixes: [SyncFix] = []
            for p in track.points.sorted(by: { $0.timestamp < $1.timestamp }) {
                // That version stored whole seconds.
                if let last = fixes.last, p.timestamp <= last.time { continue }
                guard let fix = SyncFix(GPSPoint(id: UUID(), recordedAt: p.timestamp, latitude: p.latitude, longitude: p.longitude,
                                                 horizontalAccuracy: p.horizontalAccuracyM ?? 50, altitude: p.altitudeM, speed: nil)) else { continue }
                fixes.append(fix)
            }
            return fixes.count >= 2 ? (track.id, fixes) : nil
        }
    }
}

extension SyncStore {
    /// Queues old recordings under their old ID, so that a second attempt adds nothing. The old file stays where it is.
    func adopt(_ tracks: [(id: UUID, fixes: [SyncFix])]) throws -> Int {
        let known = state
        let fresh = tracks.filter { track in
            known.nextSeq[track.id] == nil && !known.tracks.values.contains { $0.client == track.id }
        }
        guard !fresh.isEmpty else { return 0 }
        try update { s in
            for track in fresh {
                for start in stride(from: 0, to: track.fixes.count, by: 2000) {
                    s.outbox.append(.points(client: track.id, start: start, fixes: Array(track.fixes[start..<min(start + 2000, track.fixes.count)])))
                }
                s.nextSeq[track.id] = track.fixes.count
            }
        }
        return fresh.count
    }
}
