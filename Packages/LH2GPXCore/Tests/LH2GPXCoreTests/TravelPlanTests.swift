import Foundation
import Testing
import LH2GPXCore

@Test func travelDialogue() throws {
    var p: TravelPlan?
    for (q, output) in zip(["Welche Länder habe ich seit 2015 besucht?", "Davon nur Flugreisen.", "Wie lange war ich jeweils dort?", "Zeige mir die Reisen auf einer Weltkarte.", "Erstelle daraus einen Reisebericht als PDF."], [TravelPlan.Output.list,.list,.duration,.map,.pdf]) {
        p = try #require(TravelPlan.parse(q,previous:p))
        #expect(p?.output == output)
        #expect(p?.year == 2015 && p?.since == true)
        #expect(p?.flights == (q != "Welche Länder habe ich seit 2015 besucht?"))
    }
    #expect(TravelPlan.parse("Davon nur Dänemark",previous:p)?.country == "DK")
    #expect(TravelPlan.parse("Davon nur Flugreisen",previous:nil)?.output == .clarify)
    #expect(TravelPlan.parse("Welche Länder seit gestern?",previous:p)?.output == .clarify)
    #expect(TravelPlan.parse("Welche Länder im Jahr 2020?",previous:p)?.flights == false)
    #expect(TravelPlan.parse("Which countries have I visited since 2015?",previous:nil)?.year == 2015)
    #expect(TravelPlan.parse("Wie weit gestern?",previous:p) == nil)
}

@Test func travelEvidence() throws {
    func d(_ n: Double) -> Date { Date(timeIntervalSince1970:n) }
    func f(_ a: Double,_ b: Double,_ code:String = "DK") -> TravelFact { TravelFact(code:code,start:d(a),end:d(b)) }
    let visits = [f(5,15), f(10,20), f(22,25,"DE"), f(26,27)]
    #expect(TravelFact.seconds(visits,within:d(8)..<d(18)) == 10)
    #expect(TravelFact.seconds([f(4,2)],within:d(0)..<d(10)) == nil)
    #expect(TravelFact.arrivals(visits,flights:[f(1,4)]) == [0:0,1:0])
    #expect(TravelFact.arrivals(visits,flights:[f(-999999,-99998)]).isEmpty)
    let codes = try Country.classify([TrackPoint(latitude:53.14,longitude:8.21),TrackPoint(latitude:55.68,longitude:12.56),TrackPoint(latitude:0,longitude:-30)])
    #expect(codes == ["DE","DK",nil])
}

@Test func providerQualityParity() throws {
    for provider in AIProvider.allCases where provider != .apple {
        let q = "Wie weit gestern?"
        let request = try ProviderRequest(provider:provider,server:"https://example.org/v1",model:"test",question:q)
        for (action,period,place) in [("weather","gestern",""),("distance","heute",""),("distance","gestern","Berlin"),("unsupported","","")] {
            let plan = try JSONSerialization.data(withJSONObject:["action":action,"period":period,"place":place])
            let text = String(decoding:plan,as:UTF8.self)
            let json: [String:Any] = provider == .anthropic ? ["content":[["text":text]]] : ["choices":[["message":["content":text]]]]
            let data = try JSONSerialization.data(withJSONObject:json)
            #expect(throws: ProviderRequest.Failure.self) { try request.plan(data,question:q) }
            #expect(LocalQuery.validated(question:q,action:action,period:period,place:place) == nil)
        }
    }
}
