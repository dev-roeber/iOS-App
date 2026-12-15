import Foundation
import Testing
import LH2GPXCore

@Test func norwayDistanceConversation() throws {
    var cal = Calendar(identifier:.gregorian)
    cal.timeZone = try #require(TimeZone(identifier:"Europe/Berlin"))
    let now = try DistanceQuestion.dateStyle(in:cal.timeZone).parse("2026-12-15")
    func plan(_ q:String,_ context:ConversationContext = .empty) -> AssistantQueryPlan {
        AssistantQueryPlan.parse(q,context:context,now:now,calendar:cal)
    }
    guard case .destination(let norway) = plan("Wo war ich in Norwegen?"),
          case .regional(let total) = plan("Wie viel Strecke hab ich in Norwegen zurückgelegt?",.destination(norway)),
          case .regional(let year) = plan("Und davon 2022?",.regional(total.scope)),
          case .regional(let car) = plan("Wie viel davon mit dem Auto?",.regional(year.scope)),
          case .regional(let compare) = plan("Vergleiche das mit meinen Reisen nach Italien.",.regional(car.scope)),
          case .regional(let longest) = plan("Zeige mir die längste Strecke auf der Karte.",.regional(car.scope)) else {
        Issue.record("Expected complete Norway dialog"); return
    }
    #expect(total.scope.country.code == "NO")
    #expect(total.scope.interval == nil)
    #expect(year.scope.interval == LocalQuery.dates("2022",now:now,calendar:cal))
    #expect(car.scope.activity == .vehicle)
    #expect(compare.comparison?.country.code == "IT")
    #expect(compare.comparison?.interval == year.scope.interval)
    #expect(compare.comparison?.activity == .vehicle)
    #expect(longest.output == .longest)
    guard case .regional(let state) = plan("Wie viele Kilometer bin ich 2024 in Niedersachsen mit dem Fahrrad gefahren?"),
          case .regional(let english) = plan("How far did I travel in Norway in 2022 by train?"),
          case .destination(let visits) = plan("Wann war ich 2022 in Norwegen?"),
          case .regional(let years) = plan("Vergleiche 2022 mit 2024",.regional(car.scope)) else {
        Issue.record("Expected combined country, date, activity and comparison"); return
    }
    #expect(state.scope.country.code == "DE-NI")
    #expect(state.scope.activity == .bicycle)
    #expect(english.scope.activity == .train)
    #expect(visits.interval == year.scope.interval)
    #expect(years.scope.interval == year.scope.interval)
    #expect(years.comparison?.interval == LocalQuery.dates("2024",now:now,calendar:cal))
    guard case .clarify = plan("Wie weit bin ich in Norwegen 2022 und 2024 gefahren?"),
          case .clarify = plan("Wie weit bin ich in Norwegen mit dem Auto und mit dem Zug gefahren?"),
          case .clarify = plan("Und nur an Feiertagen?",.regional(car.scope)) else {
        Issue.record("Unsupported qualifiers must not broaden scope"); return
    }
}

@Test func regionalGPSAndEndpointEvidence() throws {
    let norway = try #require(Country.named("Norwegen")).indexed()
    let start = Date(timeIntervalSince1970:1_700_000_000)
    let a = TrackPoint(latitude:59.91,longitude:10.75,timestamp:start)
    let b = TrackPoint(latitude:59.92,longitude:10.75,timestamp:start.addingTimeInterval(120))
    #expect(norway.contains(a) && norway.contains(b))
    let full = try RegionalDistance.measured([a,b],country:norway)
    #expect(abs(full.meters-TrackStats.distance(a,b)) < 0.1)
    let half = try RegionalDistance.measured([a,b],country:norway,interval:start..<start.addingTimeInterval(60))
    #expect(abs(half.meters-full.meters/2) < 0.1)
    #expect(RegionalDistance.endpointEstimate([a,b],meters:2000,country:norway) == 2000)
    #expect(RegionalDistance.endpointEstimate([a,b],meters:2000,country:norway,interval:start..<start.addingTimeInterval(60)) == nil)
    let outside = TrackPoint(latitude:59.33,longitude:18.06,timestamp:start.addingTimeInterval(300))
    #expect(RegionalDistance.endpointEstimate([a,outside],meters:500000,country:norway) == nil)
    let gap = try RegionalDistance.measured([a,outside],country:norway)
    #expect(gap.meters == 0 && gap.excludedGaps == 1)
    var delayed = b; delayed.timestamp = start.addingTimeInterval(3600)
    #expect(try RegionalDistance.measured([a,delayed],country:norway).excludedGaps == 1)
    var untimed = b; untimed.timestamp = nil
    #expect(try RegionalDistance.measured([a,untimed],country:norway,interval:start..<start.addingTimeInterval(120)).meters == 0)
}

@Test func regionalBorderSampling() throws {
    let netherlands = try #require(Country.named("Niederlande")).indexed()
    // Synthetic point search across the eastern border, not personal data.
    let points = (0...100).map { TrackPoint(latitude:52.3,longitude:6.8+Double($0)*0.004) }
    let crossing = try #require(zip(points,points.dropFirst()).first { netherlands.contains($0.0) != netherlands.contains($0.1) })
    let west = TrackPoint(latitude:crossing.0.latitude,longitude:crossing.0.longitude-0.01)
    let east = TrackPoint(latitude:crossing.1.latitude,longitude:crossing.1.longitude+0.01)
    #expect(netherlands.contains(west) != netherlands.contains(east))
    let partial = try RegionalDistance.measured([west,east],country:netherlands)
    #expect(partial.meters > 0)
    #expect(partial.meters < TrackStats.distance(west,east))
}
