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

@Test func providerSeparateBudgetsAndConsentScope() throws {
    let base = "https://example.org/v1"
    let plan = try ProviderRequest(provider:.ollama,server:base,model:"test",question:"Wie weit gestern?",limit:8192)
    let text = try ProviderRequest(provider:.ollama,server:base,model:"test",question:"Explain GPX.",limit:4096,mode:.text)
    let probe = try ProviderRequest(provider:.ollama,server:base,model:"test",question:"Reply with OK.",limit:8192,mode:.probe)
    #expect(plan.limit == 1024)
    #expect(text.limit == 4096)
    #expect(probe.limit == 32)
    #expect(plan.scope != text.scope)
    #expect(text.scope != probe.scope)
    let raw = try #require(text.payload)
    let payload = try #require(JSONSerialization.jsonObject(with: raw) as? [String:Any])
    #expect(payload["stream"] as? Bool == true)
    #expect(payload["max_tokens"] as? Int == 4096)
    let messages = try #require(payload["messages"] as? [[String:String]])
    #expect(messages.count == 2)
    #expect(messages.last?["content"] == "Explain GPX.")
}

@Test func openAICompatibleStreamAndUsage() throws {
    var decoder = ProviderStreamDecoder()
    #expect(try decoder.consume("data: {\"choices\":[{\"delta\":{\"content\":\"Grüße\"}}]}",provider:.ollama) == nil)
    let first = try #require(decoder.consume("",provider:.ollama))
    #expect(first.text == "Grüße")
    #expect(!first.finished)
    _ = try decoder.consume("data: {\"choices\":[],\"usage\":{\"prompt_tokens\":12,\"completion_tokens\":3}}",provider:.ollama)
    let usage = try #require(decoder.consume("",provider:.ollama))
    #expect(usage.inputTokens == 12)
    #expect(usage.outputTokens == 3)
    _ = try decoder.consume("data: [DONE]",provider:.ollama)
    #expect(try decoder.consume("",provider:.ollama)?.finished == true)
}

@Test func anthropicStreamAndMalformedEvent() throws {
    var decoder = ProviderStreamDecoder()
    _ = try decoder.consume("event: content_block_delta",provider:.anthropic)
    _ = try decoder.consume("data: {\"type\":\"content_block_delta\",\"delta\":{\"text\":\"Hi\"}}",provider:.anthropic)
    #expect(try decoder.consume("",provider:.anthropic)?.text == "Hi")
    _ = try decoder.consume("data: {\"type\":\"message_stop\"}",provider:.anthropic)
    #expect(try decoder.consume("",provider:.anthropic)?.finished == true)
    var broken = ProviderStreamDecoder()
    _ = try broken.consume("data: {\"error\":{\"message\":\"example\"}}",provider:.ollama)
    #expect(throws: ProviderRequest.Failure.self) { try broken.consume("",provider:.ollama) }
}

@Test func destinationContextFollowUps() throws {
    let first = try #require(DestinationContext.parse("Wann war ich in den USA?",previous:nil))
    #expect(first.destination.code == "US")
    let next = try #require(DestinationContext.parse("Und in Italien?",previous:first))
    #expect(next.destination.code == "IT")
    #expect(next.interval == nil)
    let year = try #require(DestinationContext.parse("Nur 2019?",previous:next))
    #expect(year.destination.code == "IT")
    let interval = try #require(year.interval)
    #expect(Calendar.current.component(.year,from:interval.lowerBound) == 2019)
    let english = try #require(DestinationContext.parse("And in Spain?",previous:year))
    #expect(english.destination.code == "ES")
    #expect(english.interval == year.interval)
    #expect(DestinationContext.parse("Und in Italien?",previous:nil) == nil)
    #expect(DestinationContext.parse("Wie weit gestern?",previous:year) == nil)
}
