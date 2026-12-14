import Foundation
import Testing
import LH2GPXCore

@Test func countryQuestions() throws {
    for (q,code,x,y) in [("Wann war ich in den USA?","US",-74.006,40.71),("Wo war ich in Dänemark?","DK",12.51,55.69),("Wann war ich in den Niederlanden?","NL",4.9,52.37)] {
        let country = try #require(Country.parse(q)).indexed()
        #expect(country.code == code)
        #expect(country.contains(TrackPoint(latitude:y,longitude:x)))
        #expect(!country.contains(TrackPoint(latitude:52.52,longitude:13.405)))
    }
    #expect(Country.parse("Wo war ich im März?") == nil)
    #expect(Country.parse("War ich schon mal in Dänemark?")?.code == "DK")
}
@Test func normalizedMotion() {
    #expect(Mobility("in passenger vehicle") == .vehicle)
    #expect(Mobility("IN_PASSENGER_VEHICLE") == .vehicle)
    #expect(Mobility("motorcycling") == .motorcycle)
    #expect(Mobility.request("Zeig mir die Strecken die ich mit dem Flugzeug geflogen bin") == .flight)
    #expect(Mobility.request("Zeige alle Flüge im März") == nil)
    let date = Date()
    #expect(MeasurementIssue.check(meters: 3000000,start: date,end: date.addingTimeInterval(3600)) == .speed)
    #expect(MeasurementIssue.check(meters: 300,start: date,end: date.addingTimeInterval(3600)) == nil)
}

@Test(.enabled(if: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"] != nil))
func localEvidenceCheck() throws {
    let url = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LH2GPX_TEST_ARCHIVE"]!)
    let borders = try ["USA","Dänemark","Niederlande"].compactMap { try Country.parse("Wann war ich in " + $0)?.indexed() }
    var counts = [Int](repeating: 0, count: borders.count)
    var flights = 0, speed = 0
    try TimelineArchive.withJSON(at: url) { file in
        try GoogleTimelineParser.parse(fileAt: file) { record in
            switch record {
            case .visit(let visit):
                for i in borders.indices where borders[i].contains(TrackPoint(latitude: visit.latitude, longitude: visit.longitude)) { counts[i] += 1 }
            case .activity(let activity):
                if Mobility(activity.type) == .flight { flights += 1 }
                if MeasurementIssue.check(meters: activity.distanceMeters ?? 0, start: activity.start, end: activity.end) == .speed { speed += 1 }
            default: break
            }
        }
    }
    print("Local evidence:",counts,flights,speed)
}
