import Testing
import LH2GPXCore

@Test func mapChat() throws {
    #expect(Country.destination("War ich mal in den USA?")?.code == "US")
    #expect(Country.destination("War ich mal in Dänemark?")?.code == "DK")
    let hamburg = try #require(Country.destination("Wann war ich in Hamburg?")).indexed()
    let h = TrackPoint(latitude:53.55,longitude:10)
    let o = TrackPoint(latitude:53.14,longitude:8.21)
    #expect(hamburg.contains(h))
    #expect(!hamburg.contains(o))
    #expect(try Country.classify([h]) == ["DE"])
    #expect(MapQuestion.parse("Welcher Tag davon war die meiste Strecke?") == .busiestDay)
    #expect(MapQuestion.parse("Welche Strecke fahre ich am öftesten?") == .route)
    #expect(MapQuestion.parse("Welchen Ort habe ich am häufigsten besucht?") == .place)
    #expect(MapQuestion.connection([h,o]) == MapQuestion.connection([o,h]))
    #expect(MapQuestion.connection([o,o]) == nil)
}
