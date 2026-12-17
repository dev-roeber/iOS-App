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
