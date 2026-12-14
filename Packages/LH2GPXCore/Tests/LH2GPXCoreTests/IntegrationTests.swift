import Foundation
import Testing
@testable import LH2GPXCore

@Test func zipIntegrity() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".zip")
    defer { try? FileManager.default.removeItem(at: url) }
    var data = Data(base64Encoded: "UEsDBBQAAAAIAAN0jl0pu0wNBAAAAAIAAAAMAAAAcmVjb3Jkcy5qc29ui44FAFBLAQIUAxQAAAAIAAN0jl0pu0wNBAAAAAIAAAAMAAAAAAAAAAAAAACAAQAAAAByZWNvcmRzLmpzb25QSwUGAAAAAAEAAQA6AAAALgAAAAAA")!
    try data.write(to: url)
    let temp = try TimelineArchive.withJSON(at: url) { file in
        let contents = try Data(contentsOf: file)
        #expect(contents == Data("[]".utf8))
        return file
    }
    #expect(!FileManager.default.fileExists(atPath: temp.path))
    let central = data.range(of: Data([80,75,1,2]))!.lowerBound
    for field in [16,24,27] {
        data[central+field] ^= 128
        try data.write(to: url)
        #expect(throws: TimelineArchive.Failure.self) {
            try TimelineArchive.withJSON(at: url) { _ in Issue.record("invalid ZIP accepted") }
        }
        data[central+field] ^= 128
    }
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"] != nil))
func privateArchive() throws {
    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"]!)
    var count = 0
    _ = try TimelineArchive.withJSON(at: url) { file in
        try GoogleTimelineParser.parse(fileAt: file) { _ in count += 1 }
    }
    print("records:", count)
    #expect(count > 0)
}

@Test func privateSegments() {
    let points = (0...6).map { TrackPoint(latitude: 45, longitude: 10 + Double($0)*0.01, timestamp: .now, elevation: 3) }
    let zone = PrivacyZone(latitude: 45, longitude: 10.035, radius: 100)
    let parts = ExportMask.segments(points, zones: [zone], endpoints: 100)
    #expect(parts.map { $0.points.count } == [3,2])
    let xml = GPXWriter.write(parts)
    #expect(!xml.contains("<time>") && !xml.contains("<ele>"))
    #expect(ExportMask.segments(points, zones: [PrivacyZone(latitude: 45, longitude: 10, radius: 10000)], endpoints: 0).isEmpty)
}

@Test func halfMillionPoints() {
    let points = (0..<500_000).map { TrackPoint(latitude: 45, longitude: 10 + Double($0)*0.000001) }
    let result = ExportMask.segments(points, zones: [], endpoints: 100)
    #expect(result.count == 1)
    #expect((490000..<500000).contains(result.first?.points.count ?? 0))
}
