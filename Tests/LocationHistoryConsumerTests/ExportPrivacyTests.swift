import Foundation
import XCTest
import ZIPFoundation
import LocationHistoryConsumer
@testable import LocationHistoryConsumerAppSupport

final class ExportPrivacyTests: XCTestCase {
    let center = PrivacyZone(latitude: 50, longitude: 8, radius: 100)

    private func day(_ longitudes: [Double], flat: Bool = false) -> Day {
        let points = longitudes.map {
            PathPoint(lat: 50, lon: $0, time: "SECRET", accuracyM: 1, elevationM: 812)
        }
        let path = Path(startTime: "SECRET", endTime: "SECRET", activityType: "SECRET", distanceM: 42,
                        sourceType: "SECRET", points: flat ? [] : points,
                        flatCoordinates: points.flatMap { [$0.lat, $0.lon] })
        let visit = Visit(lat: 50, lon: 8, startTime: nil, endTime: nil, semanticType: "SECRET",
                          placeID: "SECRET", accuracyM: nil, sourceType: nil)
        return Day(date: "2025-01-01", visits: [visit], activities: [], paths: [path])
    }

    func testSplitsAcrossHiddenPointsAndSparseCrossingsWithoutChangingOriginal() throws {
        let privacy = ExportPrivacy(zones: [center])
        for flat in [false, true] {
            for interior in [[8.0], [], [Double.nan]] {
                let input = day([7.98, 7.99] + interior + [8.01, 8.02], flat: flat)
                let output = try XCTUnwrap(privacy.filtered([input]).first)
                XCTAssertEqual(output.paths.map { $0.points.map(\.lon) }, [[7.98, 7.99], [8.01, 8.02]])
                XCTAssertTrue(output.visits.isEmpty)
                XCTAssertTrue(output.paths.allSatisfy { $0.flatCoordinates == nil && $0.startTime == nil })
                XCTAssertEqual(input.visits.first?.placeID, "SECRET")
            }
        }
    }

    func testEndpointCirclesApplyToReturnLegAndEmptyResult() throws {
        let policy = ExportPrivacy(endpointRadius: 100)
        let original = day([8, 8.003, 8.004, 8, 8.005, 8.006, 8])
        let paths = try XCTUnwrap(policy.filtered([original]).first).paths
        XCTAssertEqual(paths.map { $0.points.map(\.lon) }, [[8.003, 8.004], [8.005, 8.006]])
        XCTAssertTrue(policy.filtered([day([8, 8.0001])]).isEmpty)
        XCTAssertEqual(ExportPrivacy().filtered([original]).first?.visits.count, 1)
    }

    func testProtectedOutputsDropMetadataAcrossAllFormats() throws {
        let copy = ExportPrivacy(zones: [center]).filtered([day([7.98, 7.99, 8, 8.01, 8.02])])
        let kmz = try KMZBuilder.build(from: copy, mode: .both)
        let archive = try Archive(data: kmz, accessMode: .read)
        let entry = try XCTUnwrap(archive.first { $0.path.hasSuffix(".kml") })
        var kml = Data()
        _ = try archive.extract(entry) { kml.append($0) }
        for output in [GPXBuilder.build(from: copy, mode: .both), KMLBuilder.build(from: copy, mode: .both),
                       try GeoJSONBuilder.build(from: copy, mode: .both), CSVBuilder.build(from: copy),
                       String(decoding: kml, as: UTF8.self)] {
            XCTAssertFalse(output.isEmpty)
            XCTAssertFalse(output.contains("SECRET"))
        }
    }

    func testCorruptOrInvalidPolicyCannotProduceUnmaskedExport() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("zones.json")
        let config = ExportPrivacy(zones: [center], endpointRadius: 200)
        try PrivacyFile.write(config, to: file)
        #if os(iOS)
        XCTAssertEqual(LocalTimelineFileProtection.currentProtection(of: file), FileProtectionType.complete.rawValue)
        #endif
        XCTAssertEqual(try PrivacyFile.read(from: file), config)
        let invalid = ExportPrivacy(zones: [.init(latitude: 91, longitude: 8, radius: 100)])
        XCTAssertTrue(invalid.filtered([day([7, 8])]).isEmpty)
        XCTAssertThrowsError(try PrivacyFile.write(invalid, to: file))
        XCTAssertEqual(try PrivacyFile.read(from: file), config)
        try Data("invalid".utf8).write(to: file)
        XCTAssertThrowsError(try PrivacyFile.read(from: file))
    }
}
