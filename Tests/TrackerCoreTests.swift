import Foundation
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
