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
    let pending = try decoder.consume("data: {\"choices\":[{\"delta\":{\"content\":\"Grüße\"}}]}",provider:.ollama)
    #expect(pending == nil)
    let firstEvent = try decoder.consume("",provider:.ollama)
    let first = try #require(firstEvent)
    #expect(first.text == "Grüße")
    #expect(!first.finished)
    _ = try decoder.consume("data: {\"choices\":[],\"usage\":{\"prompt_tokens\":12,\"completion_tokens\":3}}",provider:.ollama)
    let usageEvent = try decoder.consume("",provider:.ollama)
    let usage = try #require(usageEvent)
    #expect(usage.inputTokens == 12)
    #expect(usage.outputTokens == 3)
    _ = try decoder.consume("data: [DONE]",provider:.ollama)
    let terminal = try decoder.consume("",provider:.ollama)
    #expect(terminal?.finished == true)
}

@Test func anthropicStreamAndMalformedEvent() throws {
    var decoder = ProviderStreamDecoder()
    _ = try decoder.consume("event: content_block_delta",provider:.anthropic)
    _ = try decoder.consume("data: {\"type\":\"content_block_delta\",\"delta\":{\"text\":\"Hi\"}}",provider:.anthropic)
    let delta = try decoder.consume("",provider:.anthropic)
    #expect(delta?.text == "Hi")
    _ = try decoder.consume("data: {\"type\":\"message_stop\"}",provider:.anthropic)
    let terminal = try decoder.consume("",provider:.anthropic)
    #expect(terminal?.finished == true)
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

@Test func gatewayCatalogAndEffectiveBudget() throws {
    let base = "https://example.org/v1"
    let request = try ProviderRequest(provider:.ollama,server:base,model:"m")
    let data = Data(#"{"data":[{"id":"m","gateway_max_output_tokens":4096,"gateway_context_budget":5000},{"id":"bad","gateway_max_output_tokens":true,"gateway_context_budget":1.5},{"id":"duplicate","gateway_max_output_tokens":1},{"id":"duplicate","gateway_max_output_tokens":2}]}"#.utf8)
    let catalog = try request.modelCatalog(data)
    let model = try #require(catalog.first { $0.id == "m" })
    #expect(model.maxOutput == 4096)
    #expect(model.contextBudget == 5000)
    #expect(catalog.first { $0.id == "bad" }?.maxOutput == nil)
    #expect(catalog.first { $0.id == "bad" }?.contextBudget == nil)
    #expect(catalog.first { $0.id == "duplicate" }?.maxOutput == nil)
    let text = try ProviderRequest(provider:.ollama,server:base,model:"m",question:String(repeating:"ä",count:1000),limit:8192,mode:.text,capabilities:model)
    #expect(text.requestedLimit == 8192)
    #expect(text.limit > 0 && text.limit < 3000)
    let payload = try #require(text.payload)
    let body = try #require(JSONSerialization.jsonObject(with:payload) as? [String:Any])
    #expect(body["max_tokens"] as? Int == text.limit)
    #expect(throws: ProviderRequest.Failure.self) {
        try ProviderRequest(provider:.ollama,server:base,model:"m",question:String(repeating:"ä",count:3500),limit:8192,mode:.text,capabilities:model)
    }
    let different = try ProviderRequest(provider:.ollama,server:base,model:"other",question:"OK?",limit:8192,mode:.text,capabilities:model)
    #expect(different.limit == 8192)
    let official = try ProviderRequest(provider:.openAI,server:base,model:"m")
    #expect(try official.modelCatalog(data).first { $0.id == "m" }?.maxOutput == nil)
}

@Test func diagnosticSummaryAndRetention() throws {
    let now = Date(timeIntervalSince1970:2_000_000_000)
    var first = AIDiagnosticSample(provider:"Ollama",stage:"plan")
    first.date = now
    first.http = 200
    first.result = "Error"
    first.seconds = 2
    first.inputTokens = 20
    first.sentBytes = 100
    var second = AIDiagnosticSample(provider:"Ollama",stage:"text")
    second.date = now.addingTimeInterval(-1)
    second.http = 200
    second.result = "OK"
    second.seconds = 5
    second.outputTokens = 9
    second.receivedBytes = 50
    var third = AIDiagnosticSample(provider:"Ollama",stage:"models")
    third.date = now.addingTimeInterval(-2)
    third.seconds = 10
    let summary = AIUsageSummary([first,second,third])
    #expect(summary.count == 3)
    #expect(summary.httpSuccesses == 2)
    #expect(summary.successes == 1)
    #expect(summary.tokenReports == 0)
    #expect(summary.reportedInput == 20)
    #expect(summary.reportedOutput == 9)
    #expect(summary.medianSeconds == 5)
    #expect(summary.p95Seconds == 10)
    #expect(summary.sentBytes == 100)
    #expect(summary.receivedBytes == 50)
    #expect(AIUsageSummary([]).reportedInput == nil)
    third.date = now.addingTimeInterval(-31 * 86400)
    let retained = AIDiagnosticSample.retained([third,second,first],now:now)
    #expect(retained.count == 2)
    #expect(retained.first?.id == first.id)
    #expect(AIDiagnosticSample.retained(Array(repeating:first,count:101),now:now).count == 100)
    let encoded = try JSONEncoder().encode(first)
    let decoded = try JSONDecoder().decode(AIDiagnosticSample.self,from:encoded)
    #expect(decoded.route == nil)
}

@Test func explicitFreeChatHistory() throws {
    let pair = FreeChatPair(question:"Explain GPX",answer:"An XML format.")
    let history = FreeChatPair.bounded([pair])
    let spec = try ProviderRequest(provider:.ollama,server:"https://example.org/v1",model:"m",question:"And KML?",limit:4096,mode:.text,history:history)
    let raw = try #require(spec.payload)
    let body = try #require(JSONSerialization.jsonObject(with:raw) as? [String:Any])
    let messages = try #require(body["messages"] as? [[String:String]])
    #expect(messages.count == 4)
    #expect(messages[1]["content"] == pair.question)
    #expect(messages[2]["content"] == pair.answer)
    #expect(spec.historyCount == 1)
    let single = try ProviderRequest(provider:.ollama,server:"https://example.org/v1",model:"m",question:"And KML?",limit:4096,mode:.text)
    #expect(single.scope != spec.scope)
    #expect(throws:ProviderRequest.Failure.self) {
        try ProviderRequest(provider:.ollama,server:"https://example.org/v1",model:"m",question:"Wie weit gestern?",history:history)
    }
    #expect(FreeChatPair.bounded(Array(repeating:pair,count:6)).count == 4)
    #expect(FreeChatPair.bounded([pair,FreeChatPair(question:"x",answer:String(repeating:"ä",count:4000))]).isEmpty)
}

@Test func gatewaySamplingCapability() throws {
    let base = "https://example.org/v1"
    let catalogRequest = try ProviderRequest(provider:.ollama,server:base,model:"m")
    let models = try catalogRequest.modelCatalog(Data(#"{"data":[{"id":"m","gateway_sampling":true},{"id":"n","gateway_sampling":1}]}"#.utf8))
    let capable = try #require(models.first { $0.id == "m" })
    #expect(capable.samplingSupported)
    #expect(models.first { $0.id == "n" }?.samplingSupported == false)
    let sampling = try ProviderSampling(temperature:0.4,topP:0.8)
    let spec = try ProviderRequest(provider:.ollama,server:base,model:"m",question:"Explain GPX",mode:.text,capabilities:capable,sampling:sampling)
    let raw = try #require(spec.payload)
    let body = try #require(JSONSerialization.jsonObject(with:raw) as? [String:Any])
    #expect(body["temperature"] as? Double == 0.4)
    #expect(body["top_p"] as? Double == 0.8)
    #expect(spec.scope.contains("|sampling|"))
    #expect(throws:ProviderRequest.Failure.self) { try ProviderSampling(temperature:.nan,topP:0.8) }
    #expect(throws:ProviderRequest.Failure.self) {
        try ProviderRequest(provider:.ollama,server:base,model:"m",question:"Wie weit gestern?",capabilities:capable,sampling:sampling)
    }
}

@Test func diagnosticsAndCostEstimate() throws {
    let data = Data(#"{"gateway_uptime_s":25,"active":1,"cpu_percent":42,"ram_total_bytes":1000,"ram_available_bytes":500,"ollama_reachable":true,"loaded_models":[{"id":"m","vram_bytes":0,"context":8192}]}"#.utf8)
    let snapshot = try GatewayDiagnostics.decode(data)
    #expect(snapshot.cpu_percent == 42)
    #expect(snapshot.loaded_models?.first?.vram_bytes == 0)
    #expect(throws:ProviderRequest.Failure.self) {
        try GatewayDiagnostics.decode(Data(#"{"gateway_uptime_s":1,"active":2}"#.utf8))
    }
    var sample = AIDiagnosticSample(provider:"Ollama",stage:"text")
    sample.result = "secret-like raw text"
    sample.modelTag = "private-model-tag"
    sample.inputTokens = 1000
    sample.outputTokens = 2000
    let incomplete = AIDiagnosticSample(provider:"Ollama",stage:"text")
    let estimate = AICostEstimate(samples:[sample,incomplete],inputRate:1,outputRate:2)
    #expect(estimate.amount == 0.005)
    #expect(estimate.reports == 1 && estimate.requests == 2)
    #expect(AICostEstimate(samples:[incomplete],inputRate:1,outputRate:2).amount == nil)
    let csv = AIDiagnosticExport.csv([sample])
    #expect(!csv.contains("private-model-tag"))
    #expect(!csv.contains("secret-like"))
    #expect(csv.contains("Error"))
    let base = "https://example.org/v1"
    let catalogRequest = try ProviderRequest(provider:.ollama,server:base,model:"m")
    let catalog = try catalogRequest.modelCatalog(Data(#"{"data":[{"id":"m","gateway_diagnostics":true}]}"#.utf8))
    let capable = try #require(catalog.first)
    let request = try ProviderRequest(provider:.ollama,server:base,model:"m",capabilities:capable,diagnostics:true)
    #expect(request.url.path == "/v1/diagnostics")
    #expect(request.payload == nil)
    #expect(throws:ProviderRequest.Failure.self) {
        try ProviderRequest(provider:.ollama,server:base,model:"m",diagnostics:true)
    }
}

@Test func sseByteFramingAndTruncatedStreams() throws {
    let chunks = [
        "\u{FEFF}: keepalive\r\n\r\n",
        "data: {\"choices\":[{\"delta\":{\"content\":\"Grüße 🌍\"}}]}\r\n\r\n",
        "data: {\"choices\":[{\"delta\":{},\"finish_reason\":\"length\"}]}\n\n",
        "data: {\"choices\":[],\"usage\":{\"prompt_tokens\":true,\"completion_tokens\":2}}\n\n",
        "data: [DONE]\r\r"
    ]
    var parser = ProviderSSEFramer()
    var text = ""
    var reason: String?
    var output: Int?
    for chunk in chunks {
        for byte in chunk.utf8 {
            if let delta = try parser.consume(byte,provider:.ollama) {
                text += delta.text
                if let value = delta.finishReason { reason = value }
                if let value = delta.outputTokens { output = value }
                #expect(delta.inputTokens == nil)
            }
        }
    }
    try parser.requireComplete()
    #expect(text == "Grüße 🌍")
    #expect(reason == "length")
    #expect(output == 2)
    var truncated = ProviderSSEFramer()
    for byte in chunks[1].utf8 { _ = try truncated.consume(byte,provider:.ollama) }
    #expect(throws:ProviderRequest.Failure.self) { try truncated.requireComplete() }
    var invalid = ProviderSSEFramer()
    _ = try invalid.consume(0xff,provider:.ollama)
    #expect(throws:ProviderRequest.Failure.self) { try invalid.consume(10,provider:.ollama) }
}

@Test func providerDataScopeRegression() throws {
    let base = "https://example.org/v1"
    for p in AIProvider.allCases where p != .apple {
        let q = "Explain GPX."
        let spec = try ProviderRequest(provider:p,server:base,model:"test",question:q,limit:4096,mode:.text)
        let raw = try #require(spec.payload)
        let body = try #require(JSONSerialization.jsonObject(with:raw) as? [String:Any])
        let messages = try #require(body["messages"] as? [[String:String]])
        #expect(messages.last?["content"] == q)
        #expect(messages.count == (p == .anthropic ? 1 : 2))
        #expect(!String(decoding:raw,as:UTF8.self).contains("Authorization"))
        #expect(spec.historyCount == 0)
        #expect(spec.url.scheme == "https")
        #expect(throws:ProviderRequest.Failure.self) {
            try ProviderRequest(provider:p,server:base,model:"test",question:"x\u{0}",mode:.text)
        }
    }
}
