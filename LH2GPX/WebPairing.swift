import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

enum WebPairing {
    static let origin = "https://lh2gpx.devroeber.de"
    static let prefix = origin + "/pair#"

    static func code(_ input: String, scanned: Bool) -> String? {
        guard input.utf8.count <= 100, input.utf8.allSatisfy({ $0 < 128 }) else { return nil }
        if scanned && !input.hasPrefix(prefix) { return nil }
        let raw = input.hasPrefix(prefix) ? String(input.dropFirst(prefix.count)) :
            input.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard raw.utf8.count == 20,
              raw.utf8.allSatisfy({ (65...90).contains($0) || (50...55).contains($0) }) else { return nil }
        return raw
    }

    static func claim(code input: String, name: String) -> URLRequest? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = code(input, scanned: false), (1...48).contains(label.unicodeScalars.count),
              label.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        var request = URLRequest(url: URL(string: origin + "/api/v1/devices/claim")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("1", forHTTPHeaderField: "X-Web1")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["code": value, "name": label])
        return request
    }

    static func token(_ data: Data) -> Data? {
        struct Reply: Decodable { let token: String; let state: String }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data),
              reply.state == "pending", reply.token.utf8.count == 43,
              reply.token.utf8.allSatisfy({ (65...90).contains($0) || (97...122).contains($0)
                  || (48...57).contains($0) || $0 == 45 || $0 == 95 }) else { return nil }
        return Data(reply.token.utf8)
    }
}

struct LiveBatch: Encodable {
    struct Fix: Encodable {
        let lat, lon: Double
        let time: Date
        let accuracy_m: Double?
        let altitude: Double?
    }
    let batch = UUID()
    let consent = true
    let battery_percent: Int?
    let points: [Fix]

    init?(points: [GPSPoint], consentSince: Date?, batteryPercent: Int? = nil) {
        guard let since = consentSince, (1...128).contains(points.count),
              points.allSatisfy({ $0.isValid && $0.recordedAt >= since }) else { return nil }
        self.battery_percent = batteryPercent.flatMap { (0...100).contains($0) ? $0 : nil }
        self.points = points.map {
            Fix(
                lat: $0.latitude,
                lon: $0.longitude,
                time: $0.recordedAt,
                accuracy_m: (0...100000).contains($0.horizontalAccuracy) ? $0.horizontalAccuracy : nil,
                altitude: $0.altitude.flatMap { (-12000...100000).contains($0) ? $0 : nil }
            )
        }
    }

    func request(key: Data) throws -> URLRequest {
        guard key.count == 43, let token = String(data: key, encoding: .ascii),
              token.range(of: "^[A-Za-z0-9_-]{43}$", options: .regularExpression) != nil
        else { throw TrackerError.missingToken }
        var req = URLRequest(url: URL(string: WebPairing.origin + "/api/v1/live/ingest")!, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.setValue(WebPairing.origin, forHTTPHeaderField: "Origin")
        req.setValue("1", forHTTPHeaderField: "X-Web1")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        let encoder = TrackerPolicy.encoder()
        encoder.outputFormatting = .sortedKeys
        req.httpBody = try encoder.encode(self)
        return req
    }

    struct Receipt: Decodable {
        let track: UUID?
        let duplicate: Bool
    }
}
