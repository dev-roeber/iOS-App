import Foundation
import XCTest
@testable import TrackerCore

final class WebPairingTests: XCTestCase {
    let code = "ABCDEFGHIJKLMNOP2345"
    func testScanRequiresExactTrustedURL() {
        let url = WebPairing.prefix + code
        XCTAssertEqual(WebPairing.code(url, scanned: true), code)
        XCTAssertEqual(WebPairing.code(code.lowercased(), scanned: false), code)
        for invalid in [code, url + "?", url + "/extra", url.replacingOccurrences(of: "https:", with: "http:"),
                        url.replacingOccurrences(of: ".de/", with: ".de.example/"),
                        url.replacingOccurrences(of: ".de/", with: ".de@other.example/"),
                        WebPairing.prefix + String(code.dropFirst()), WebPairing.prefix + String(code.dropLast()) + "1"] {
            XCTAssertNil(WebPairing.code(invalid, scanned: true))
        }
    }

    func testRequestContainsOnlyNameAndCode() throws {
        let request = try XCTUnwrap(WebPairing.claim(code: code, name: " Test "))
        XCTAssertEqual(request.url?.absoluteString, "https://lh2gpx.devroeber.de/api/v1/devices/claim")
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), WebPairing.origin)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-Web1"), "1")
        let body = try JSONDecoder().decode([String:String].self, from: XCTUnwrap(request.httpBody))
        XCTAssertEqual(body, ["code": code, "name": "Test"])
        for bad in [" ", "a\nb", String(repeating: "a", count: 49)] {
            XCTAssertNil(WebPairing.claim(code: code, name: bad))
        }
    }

    func testKeyRequiresPendingStateAndValidFormat() throws {
        let key = String(repeating: "A", count: 43)
        func reply(_ token: String, _ state: String) throws -> Data {
            try JSONEncoder().encode(["token":token, "state":state])
        }
        XCTAssertEqual(WebPairing.token(try reply(key, "pending")), Data(key.utf8))
        XCTAssertNil(WebPairing.token(try reply(key, "active")))
        XCTAssertNil(WebPairing.token(try reply("bad", "pending")))
    }

    func testLiveBatchEncodesAccuracyAndBatteryPercent() throws {
        let now = Date()
        let pt = GPSPoint(id: UUID(), recordedAt: now, latitude: 53.14, longitude: 8.21, horizontalAccuracy: 7.5, altitude: 14.0, speed: 1.2)
        let batch = try XCTUnwrap(LiveBatch(points: [pt], consentSince: now.addingTimeInterval(-5), batteryPercent: 84))
        let req = try batch.request(key: Data(String(repeating: "A", count: 43).utf8))
        let body = try XCTUnwrap(String(data: XCTUnwrap(req.httpBody), encoding: .utf8))
        XCTAssertTrue(body.contains("\"battery_percent\":84"))
        XCTAssertTrue(body.contains("\"accuracy_m\":7.5"))
    }
}
