import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TrackerCore

final class TrackerCoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func point(at date: Date, latitude: Double = 53, accuracy: Double = 12) -> GPSPoint {
        GPSPoint(id: UUID(), recordedAt: date, latitude: latitude, longitude: 8,
                 horizontalAccuracy: accuracy, altitude: 12, speed: 2)
    }
    func testFreshnessAndAccuracy() {
        XCTAssertTrue(TrackerPolicy.accepts(point(at: now), after: nil, now: now))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now.addingTimeInterval(-61)), after: nil, now: now))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now.addingTimeInterval(6)), after: nil, now: now))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now, latitude: 91), after: nil, now: now))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now, accuracy: -1), after: nil, now: now))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now, accuracy: 101), after: nil, now: now))
    }
    func testInterval() {
        let previous = point(at: now.addingTimeInterval(-9))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now), after: previous, now: now))
        XCTAssertTrue(TrackerPolicy.accepts(point(at: now), after: point(at: now.addingTimeInterval(-10)), now: now))
    }
    func testCustomInterval() {
        let previous = point(at: now.addingTimeInterval(-2))
        XCTAssertTrue(TrackerPolicy.accepts(point(at: now), after: previous, now: now, interval: 1))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now), after: previous, now: now, interval: 3))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now), after: nil, now: now, interval: 0))
        XCTAssertFalse(TrackerPolicy.accepts(point(at: now), after: nil, now: now, interval: 301))
    }
    func testEndpoint() throws {
        XCTAssertEqual(try TrackerPolicy.endpoint("https://example.org/points").host, "example.org")
        for invalid in ["http://example.org", "https://u:p@example.org", "https://example.org?a=1", "https://example.org/#x", "https://", "file:///tmp/x"] {
            XCTAssertThrowsError(try TrackerPolicy.endpoint(invalid))
        }
    }
    func testReceipt() throws {
        let a = point(at: now), b = point(at: now)
        let decoder = JSONDecoder()
        func receipt(_ ids: [UUID]) throws -> UploadReceipt {
            let json = try JSONSerialization.data(withJSONObject: ["acceptedIDs": ids.map(\.uuidString)])
            return try decoder.decode(UploadReceipt.self, from: json)
        }
        XCTAssertEqual(try receipt([a.id]).verified(for: [a,b]), Set([a.id]))
        XCTAssertThrowsError(try receipt([a.id,a.id]).verified(for: [a,b]))
        XCTAssertThrowsError(try receipt([UUID()]).verified(for: [a,b]))
        XCTAssertEqual(try receipt([]).verified(for: [a,b]), [])
    }
    func testPointEncoding() throws {
        let p = point(at: now)
        XCTAssertEqual(try TrackerPolicy.decoder().decode(GPSPoint.self, from: TrackerPolicy.encoder().encode(p)), p)
        let data = try TrackerPolicy.encoder().encode(UploadBatch(points: [p]))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(json["schemaVersion"] as? Int, 1)
        XCTAssertEqual((json["points"] as? [[String:Any]])?.count, 1)
    }
}

extension TrackerCoreTests {
    func testLiveConsentAndRetry() throws {
        let fix = point(at: now)
        XCTAssertNil(LiveBatch(points: [fix], consentSince: nil))
        XCTAssertNil(LiveBatch(points: [fix], consentSince: now.addingTimeInterval(1)))
        XCTAssertNil(LiveBatch(points: Array(repeating: fix, count: 129), consentSince: now))
        let batch = try XCTUnwrap(LiveBatch(points: [fix], consentSince: now))
        XCTAssertThrowsError(try batch.request(key: Data()))
        let key = Data(repeating: 65, count: 43)
        let request = try batch.request(key: key)
        XCTAssertEqual(request.url?.absoluteString, "https://lh2gpx.devroeber.de/api/v1/live/ingest")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Origin"), WebPairing.origin)
        XCTAssertEqual(request.httpBody, try batch.request(key: key).httpBody)
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as? [String:Any])
        XCTAssertEqual(body["consent"] as? Bool, true)
        XCTAssertEqual(body["batch"] as? String, batch.batch.uuidString)
        XCTAssertEqual((body["points"] as? [[String:Any]])?.first?["lat"] as? Double, fix.latitude)
    }
}

extension TrackerCoreTests {
    func testOneShotExcludesEarlierPointsAndDecodesReceipt() throws {
        let before = point(at: now.addingTimeInterval(-1))
        let current = point(at: now)
        XCTAssertNil(LiveBatch(points: [before, current], consentSince: now))
        let one = try XCTUnwrap(LiveBatch(points: [current], consentSince: now))
        XCTAssertEqual(one.points.count, 1)
        let id = UUID()
        let data = try JSONSerialization.data(withJSONObject: ["track": id.uuidString, "duplicate": true])
        let receipt = try JSONDecoder().decode(LiveBatch.Receipt.self, from: data)
        XCTAssertEqual(receipt.track, id)
        XCTAssertTrue(receipt.duplicate)
        XCTAssertThrowsError(try JSONDecoder().decode(LiveBatch.Receipt.self, from: Data("{}".utf8)))
    }
}

extension TrackerCoreTests {
    func testStationaryLiveStartKeepsConsentBoundaryAndInterval() {
        let local = point(at: now.addingTimeInterval(-1))
        let first = point(at: now)
        func allowed(_ point: GPSPoint, _ last: GPSPoint?) -> Bool {
            TrackerPolicy.acceptsLive(point, since: now, previous: last, now: point.recordedAt, interval: 10)
        }
        XCTAssertFalse(allowed(local, nil))
        XCTAssertTrue(allowed(first, local))
        XCTAssertFalse(allowed(point(at: now.addingTimeInterval(9)), first))
        XCTAssertTrue(allowed(point(at: now.addingTimeInterval(10)), first))
        XCTAssertFalse(allowed(point(at: now, accuracy: 101), nil))
    }
}
