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

    /// Code of "In der App öffnen" on the website: lh2gpx://pair#CODE. Never pairs by itself.
    static func code(link: URL) -> String? {
        guard link.scheme == "lh2gpx", link.host == "pair", let code = link.fragment else { return nil }
        return self.code(prefix + code, scanned: true)
    }

    static func claim(code input: String, name: String, model: String = "iPhone") -> URLRequest? {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let value = code(input, scanned: false), (1...48).contains(label.unicodeScalars.count),
              label.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        var request = URLRequest(url: URL(string: origin + "/api/v1/devices/claim")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("1", forHTTPHeaderField: "X-Web1")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONEncoder().encode(["code": value, "name": label, "platform": "ios", "model": String(model.prefix(48))])
        return request
    }

    /// Answer to a request: the key waits until the browser confirms it.
    struct Request: Codable, Equatable {
        let key: Data
        let name: String
        /// Two digits, the same as in the browser.
        let check: String?
        let expires: Date
    }

    /// nil for a server that does not report the state of a request yet.
    static func request(_ data: Data, name: String, now: Date = Date()) -> Request? {
        struct Reply: Decodable { let expires_in: Double; let check: String? }
        guard let key = token(data), let reply = try? JSONDecoder().decode(Reply.self, from: data),
              (1...86_400).contains(reply.expires_in) else { return nil }
        return Request(key: key, name: name, check: digits(reply.check), expires: now.addingTimeInterval(reply.expires_in))
    }

    private static func digits(_ text: String?) -> String? {
        guard let text, text.utf8.count == 2, text.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return text
    }

    /// State of this device in the Webkonto.
    struct Device: Decodable, Equatable {
        enum State: String, Decodable { case pending, ready, gone }
        let state: State
        var expires_in: Double?
        var label: String?
        var check: String?
        var sync: Bool?
        var account: String?
    }
    static func device(_ data: Data) -> Device? { try? JSONDecoder().decode(Device.self, from: data) }

    /// `wait`: the server answers as soon as the request is no longer pending, at the latest after 20 s.
    static func state(of key: Data, wait: Bool) -> URLRequest? {
        authorized("GET", key, query: wait ? "?wait=20&have=pending" : "", timeout: wait ? 30 : 15)
    }
    /// Withdraws a request or disconnects the device.
    static func withdraw(_ key: Data) -> URLRequest? { authorized("DELETE", key, query: "", timeout: 15) }

    private static func authorized(_ method: String, _ key: Data, query: String, timeout: TimeInterval) -> URLRequest? {
        guard key.count == 43, let token = String(data: key, encoding: .ascii) else { return nil }
        var request = URLRequest(url: URL(string: origin + "/api/v1/sync/settings" + query)!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue(origin, forHTTPHeaderField: "Origin")
        request.setValue("1", forHTTPHeaderField: "X-Web1")
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        return request
    }

    /// Why the server refused a code, in words.
    static func refusal(status: Int, _ data: Data) -> String {
        struct Reply: Decodable { let detail: String }
        switch status {
        case 409:
            switch (try? JSONDecoder().decode(Reply.self, from: data))?.detail {
            case "expired": return "Dieser Code ist abgelaufen. Erstelle im Browser einen neuen."
            case "used": return "Dieser Code wurde schon verwendet. Erstelle im Browser einen neuen."
            case "full": return "In deinem Webkonto sind schon alle drei Plätze belegt. Trenne dort zuerst ein Gerät."
            case "unknown": return "Diesen Code kennt das Webkonto nicht. Scanne ihn noch einmal."
            default: return "Code ungültig, abgelaufen oder bereits verwendet."
            }
        case 429: return "Zu viele Versuche. Warte kurz und versuche es dann noch einmal."
        case 500...: return "Das Webkonto antwortet gerade nicht. Versuche es gleich noch einmal."
        default: return "Anfrage abgelehnt. Erstelle im Browser einen neuen Code."
        }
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
        req.httpBody = try TrackerPolicy.preciseEncoder().encode(self)
        return req
    }

    struct Receipt: Decodable {
        let track: UUID?
        let duplicate: Bool
    }
}
