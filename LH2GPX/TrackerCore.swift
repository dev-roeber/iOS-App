import Foundation

struct GPSPoint: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let recordedAt: Date
    let latitude: Double
    let longitude: Double
    let horizontalAccuracy: Double
    let altitude: Double?
    let speed: Double?

    var isValid: Bool {
        latitude.isFinite && (-90...90).contains(latitude) &&
        longitude.isFinite && (-180...180).contains(longitude) &&
        horizontalAccuracy.isFinite && (0...100).contains(horizontalAccuracy) &&
        recordedAt.timeIntervalSince1970.isFinite &&
        (altitude?.isFinite ?? true) &&
        (speed.map { $0.isFinite && $0 >= 0 } ?? true)
    }
}

struct UploadBatch: Encodable {
    let schemaVersion = 1
    let points: [GPSPoint]
}

struct UploadReceipt: Decodable {
    let acceptedIDs: [UUID]
    func verified(for points: [GPSPoint]) throws -> Set<UUID> {
        let ids = Set(acceptedIDs)
        guard ids.count == acceptedIDs.count, ids.isSubset(of: Set(points.map(\.id))) else {
            throw TrackerError.invalidResponse
        }
        return ids
    }
}

enum TrackerError: LocalizedError {
    case invalidEndpoint, missingToken, invalidResponse, queueFull, invalidPoint, http(Int)
    var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return "Gib eine Adresse mit https:// ein. Lass Zugangsdaten und Zusätze ab ? oder # weg."
        case .missingToken: return "Prüfe den Zugangsschlüssel für deinen Server."
        case .invalidResponse: return "Der Server hat den Empfang nicht bestätigt. Die Punkte bleiben auf dem iPhone."
        case .queueFull: return "Die Liste ist voll. Sichere deine Punkte, bevor du sie löschst."
        case .invalidPoint: return "Ungültiger lokaler GPS-Punkt."
        case .http(let code): return "Server antwortet mit HTTP \(code)."
        }
    }
}

enum TrackerPolicy {
    static let minimumInterval: TimeInterval = 10
    static let capacity = 10_000
    static let batchSize = 100

    static func endpoint(_ text: String) throws -> URL {
        guard let c = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "https",
              let host = c.host, !host.isEmpty,
              c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
              let url = c.url else { throw TrackerError.invalidEndpoint }
        return url
    }
    static func accepts(_ point: GPSPoint, after previous: GPSPoint?, now: Date, interval: TimeInterval = minimumInterval) -> Bool {
        let age = now.timeIntervalSince(point.recordedAt)
        return interval.isFinite && (1...300).contains(interval) && point.isValid && age >= -5 && age <= 60 &&
            (previous.map { point.recordedAt.timeIntervalSince($0.recordedAt) >= interval } ?? true)
    }
    static func acceptsLive(_ point: GPSPoint, since: Date, previous: GPSPoint?, now: Date, interval: TimeInterval) -> Bool {
        guard point.recordedAt >= since else { return false }
        let prior = previous.flatMap { $0.recordedAt >= since ? $0 : nil }
        return accepts(point, after: prior, now: now, interval: interval)
    }
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
