import Foundation

/// Body sizes and reported tokens only. No prompt, response, endpoint, or key.
public struct AIDiagnosticSample: Codable, Identifiable, Sendable {
    public var id = UUID()
    public var date = Date()
    public let provider: String
    public let stage: String
    public var http: Int?
    public var seconds: Double = 0
    public var firstText: Double?
    public var inputTokens: Int?
    public var outputTokens: Int?
    public var sentBytes: Int = 0
    public var receivedBytes: Int = 0
    public var result: String = ""
    public var finishReason: String?
    public var route: String?
    public var modelTag: String?

    public init(provider: String, stage: String) {
        self.provider = provider
        self.stage = stage
    }

    public static func retained(_ entries: [Self], now: Date = .now) -> [Self] {
        let cutoff = now.addingTimeInterval(-30 * 86400)
        return Array(entries.filter { $0.date >= cutoff && $0.date <= now }
            .sorted { $0.date > $1.date }.prefix(100))
    }
}

public struct AIUsageSummary: Sendable {
    public let count: Int
    public let successes: Int
    public let httpSuccesses: Int
    public let httpReports: Int
    public let reportedInput: Int?
    public let reportedOutput: Int?
    public let tokenReports: Int
    public let sentBytes: Int
    public let receivedBytes: Int
    public let medianSeconds: Double?
    public let p95Seconds: Double?

    public init(_ samples: [AIDiagnosticSample]) {
        count = samples.count
        successes = samples.filter { $0.result == "OK" }.count
        httpSuccesses = samples.filter { $0.http == 200 }.count
        httpReports = samples.filter { $0.http != nil }.count
        let inputs = samples.compactMap(\.inputTokens).filter { (0...2_000_000).contains($0) }
        let outputs = samples.compactMap(\.outputTokens).filter { (0...2_000_000).contains($0) }
        reportedInput = inputs.isEmpty ? nil : inputs.reduce(0,+)
        reportedOutput = outputs.isEmpty ? nil : outputs.reduce(0,+)
        tokenReports = samples.filter { sample in
            guard let input = sample.inputTokens, let output = sample.outputTokens else { return false }
            return (0...2_000_000).contains(input) && (0...2_000_000).contains(output)
        }.count
        sentBytes = samples.reduce(0) { $0 + min(2_097_152,max(0,$1.sentBytes)) }
        receivedBytes = samples.reduce(0) { $0 + min(2_097_152,max(0,$1.receivedBytes)) }
        let times = samples.map(\.seconds).filter { $0.isFinite && $0 >= 0 }.sorted()
        func percentile(_ fraction: Double) -> Double? {
            guard !times.isEmpty else { return nil }
            let rank = max(0,Int(ceil(Double(times.count) * fraction)) - 1)
            return times[rank]
        }
        medianSeconds = percentile(0.5)
        p95Seconds = percentile(0.95)
    }
}

/// Optional values remain unknown when the gateway cannot measure them.
public struct GatewayDiagnostics: Decodable, Sendable {
    public struct LoadedModel: Decodable, Sendable, Identifiable {
        public let id: String
        public let size_bytes: Int64?
        public let vram_bytes: Int64?
        public let context: Int?
    }
    public let gateway_uptime_s: Int?
    public let host_uptime_s: Int?
    public let cpu_percent: Double?
    public let ram_total_bytes: Int64?
    public let ram_available_bytes: Int64?
    public let active: Int?
    public let accepted: Int?
    public let busy_rejections: Int?
    public let ollama_reachable: Bool?
    public let loaded_models: [LoadedModel]?

    public static func decode(_ data: Data) throws -> Self {
        guard data.count <= 65536 else { throw ProviderRequest.Failure.response }
        let value = try JSONDecoder().decode(Self.self,from:data)
        guard let uptime = value.gateway_uptime_s, uptime >= 0,
              let active = value.active, (0...1).contains(active),
              value.host_uptime_s.map({ $0 >= 0 }) != false,
              value.accepted.map({ $0 >= 0 }) != false,
              value.busy_rejections.map({ $0 >= 0 }) != false,
              value.cpu_percent.map({ $0.isFinite && (0...100).contains($0) }) != false,
              value.ram_total_bytes.map({ $0 > 0 }) != false,
              value.ram_available_bytes.map({ $0 >= 0 && $0 <= (value.ram_total_bytes ?? Int64.max) }) != false,
              (value.loaded_models?.count ?? 0) <= 64,
              Set((value.loaded_models ?? []).map(\.id)).count == (value.loaded_models?.count ?? 0),
              value.loaded_models?.allSatisfy({ model in
                  model.id.count <= 160 && LocalQuery.accepts(model.id) &&
                  model.size_bytes.map({ $0 >= 0 }) != false &&
                  model.vram_bytes.map({ $0 >= 0 }) != false &&
                  model.context.map({ $0 > 0 }) != false
              }) != false else { throw ProviderRequest.Failure.response }
        return value
    }
}

public struct AICostEstimate: Sendable {
    public let amount: Double?
    public let reports: Int
    public let requests: Int
    public init(samples:[AIDiagnosticSample],inputRate:Double,outputRate:Double) {
        requests = samples.count
        let valid = samples.compactMap { sample -> (Int,Int)? in
            guard let input = sample.inputTokens,let output = sample.outputTokens,
                  (0...2_000_000).contains(input),(0...2_000_000).contains(output) else { return nil }
            return (input,output)
        }
        reports = valid.count
        guard inputRate.isFinite,outputRate.isFinite,(0...100000).contains(inputRate),(0...100000).contains(outputRate),!valid.isEmpty else { amount = nil; return }
        amount = valid.reduce(0.0) { $0 + (Double($1.0)*inputRate + Double($1.1)*outputRate)/1_000_000 }
    }
}

public enum AIDiagnosticExport {
    /// Fixed categorical fields only. No raw error text, model tag, URL or content.
    public static func csv(_ samples: [AIDiagnosticSample]) -> String {
        let formatter = ISO8601DateFormatter()
        let providers = Set(AIProvider.allCases.map(\.rawValue) + ["On-device"])
        let stages = Set(["models","plan","planProbe","text","probe","chat","serverDiagnostics","appleText"])
        let routes = Set(["local","apple","appleText","appleSummary","externalPlan","externalText","fallback","configuration"])
        var rows = ["date,provider,stage,route,result,http,duration_s,first_text_s,input_tokens,output_tokens,submitted_body_bytes,read_body_bytes"]
        for item in samples {
            let result = ["OK","Clarification","Cancelled","Incomplete"].contains(item.result) ? item.result : "Error"
            let fields: [String] = [formatter.string(from:item.date),providers.contains(item.provider) ? item.provider : "Other",
                          stages.contains(item.stage) ? item.stage : "Other",routes.contains(item.route ?? "") ? (item.route ?? "") : "",
                          result,item.http.map(String.init) ?? "",String(item.seconds),
                          item.firstText.map { String($0) } ?? "",item.inputTokens.map(String.init) ?? "",
                          item.outputTokens.map(String.init) ?? "",String(item.sentBytes),String(item.receivedBytes)]
            rows.append(fields.joined(separator:","))
        }
        return rows.joined(separator:"\n")
    }
}
