import Foundation
import Testing
import LH2GPXCore

@Test func providerIsolation() throws {
    for bad in ["http://localhost", "https://user:pass@host", "https://host/?key=x", "https://host/#x", "https://host/../v1"] {
        #expect(throws: ProviderRequest.Failure.self) { try ProviderRequest(provider:.compatible,server:bad,model:"") }
    }
    for p in AIProvider.allCases where p != .apple {
        let question = "Wie weit gestern?"
        let r = try ProviderRequest(provider:p,server:"https://example.org/v1",model:"m",question:question)
        #expect((r.base.host == "example.org") == p.custom)
        #expect(throws: ProviderRequest.Failure.self) { try r.headers(key:"x\ny") }
        let body = try #require(r.payload)
        #expect(String(decoding:body,as:UTF8.self).contains(question))
        let plan = #"{"action":"distance","period":"gestern","place":""}"#
        let json: [String:Any] = p == .anthropic ? ["content":[["text":plan]]] : ["choices":[["message":["content":plan]]]]
        let data = try JSONSerialization.data(withJSONObject:json)
        let result = try r.plan(data,question:question)
        #expect(result.0.operation == .distance)
        #expect(throws: ProviderRequest.Failure.self) { try r.plan(data,question:"Wie weit heute?") }
        #expect(try r.models(Data(#"{"data":[{"id":"b"},{"id":"a"}]}"#.utf8)) == ["a","b"])
    }
}
