import Foundation
import CoreFoundation

public enum AIProvider: String, CaseIterable, Sendable, Codable {
    case apple = "Apple Intelligence"
    case openAI = "OpenAI"
    case anthropic = "Anthropic Claude"
    case gemini = "Google Gemini"
    case ollama = "Ollama"
    case studio = "LM Studio"
    case compatible = "OpenAI-compatible"

    public var custom: Bool { [.ollama, .studio, .compatible].contains(self) }
    public var base: String {
        switch self {
        case .openAI: "https://api.openai.com/v1"
        case .anthropic: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        default: ""
        }
    }
}

/// Only explicit gateway policy metadata, never guessed model specifications.
public struct ProviderModel: Sendable, Equatable, Identifiable {
    public let id: String
    public let maxOutput: Int?
    public let contextBudget: Int?
    public let samplingSupported: Bool
    public let diagnosticsSupported: Bool

    private static func integer(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let integer = Int(exactly:number.doubleValue), (1...2_000_000).contains(integer) else { return nil }
        return integer
    }

    fileprivate init(id: String, entry: [String:Any], custom: Bool) {
        self.id = id
        maxOutput = custom ? Self.integer(entry["gateway_max_output_tokens"]) : nil
        contextBudget = custom ? Self.integer(entry["gateway_context_budget"]) : nil
        samplingSupported = custom && (entry["gateway_sampling"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } == true
        diagnosticsSupported = custom && (entry["gateway_diagnostics"] as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } == true
    }
}

/// Only complete, explicitly selected free-chat pairs may enter an external request.
public struct FreeChatPair: Sendable, Equatable {
    public let question: String
    public let answer: String
    public init(question:String,answer:String) { self.question = question; self.answer = answer }
    public static func bounded(_ pairs: [Self]) -> [Self] {
        var selected: [Self] = []
        var bytes = 0
        for pair in pairs.suffix(4).reversed() {
            let size = pair.question.utf8.count + pair.answer.utf8.count
            if size > 6000 - bytes || pair.question.isEmpty || pair.answer.isEmpty { break }
            selected.insert(pair,at:0)
            bytes += size
        }
        return selected
    }
}

public struct ProviderSampling: Sendable, Equatable {
    public let temperature: Double
    public let topP: Double
    public init(temperature:Double,topP:Double) throws {
        guard temperature.isFinite, topP.isFinite, (0...2).contains(temperature), (0.01...1).contains(topP) else { throw ProviderRequest.Failure.input }
        self.temperature = temperature
        self.topP = topP
    }
}

public struct ProviderRequest: Sendable {
    public enum Failure: Error { case endpoint, model, input, response, unsupported, context }
    public enum Mode: String, Sendable { case plan, text, probe }
    public let provider: AIProvider
    public let base: URL
    public let url: URL
    public let model: String
    public let payload: Data?
    public let limit: Int
    public let requestedLimit: Int
    public let mode: Mode
    public let historyCount: Int
    public let sampling: ProviderSampling?
    public let diagnostics: Bool
    public var streaming: Bool { mode != .plan }
    public var account: String { provider.rawValue + "|" + base.absoluteString }
    public var scope: String {
        var parts = [account,model,String(limit),mode.rawValue]
        if historyCount > 0 { parts.append("history") }
        if diagnostics { parts.append("diagnostics") }
        if let sampling { parts += ["sampling",String(sampling.temperature),String(sampling.topP)] }
        return parts.joined(separator:"|")
    }

    public init(provider: AIProvider, server: String, model: String, question: String? = nil, limit: Int = 128, mode: Mode = .plan, capabilities: ProviderModel? = nil, history: [FreeChatPair] = [], sampling: ProviderSampling? = nil, diagnostics: Bool = false) throws {
        let address = (provider.custom ? server : provider.base).trimmingCharacters(in: .whitespacesAndNewlines)
        guard provider != .apple, address.count < 512, !address.contains("\\"),
              let components = URLComponents(string: address), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil, !components.percentEncodedPath.contains("%"),
              !components.path.split(separator: "/").contains(".."), let base = components.url else { throw Failure.endpoint }
        self.provider = provider
        self.base = base
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.mode = mode
        guard history.isEmpty || (mode == .text && question != nil && history == FreeChatPair.bounded(history)) else { throw Failure.input }
        historyCount = history.count
        guard sampling == nil || (mode == .text && provider.custom && capabilities?.id == self.model && capabilities?.samplingSupported == true) else { throw Failure.input }
        self.sampling = sampling
        guard !diagnostics || (provider.custom && question == nil && mode == .plan && capabilities?.id == self.model && capabilities?.diagnosticsSupported == true) else { throw Failure.input }
        self.diagnostics = diagnostics
        let wanted = mode == .plan ? min(1024, max(64,limit)) : (mode == .probe ? 32 : min(8192, max(256,limit)))
        requestedLimit = wanted
        let policy = provider.custom && capabilities?.id == self.model ? capabilities : nil
        let ceiling = min(wanted, policy?.maxOutput ?? wanted)
        guard let question else {
            self.limit = ceiling
            url = base.appendingPathComponent(diagnostics ? "diagnostics" : "models")
            payload = nil
            return
        }
        guard !self.model.isEmpty, self.model.count <= 160, LocalQuery.accepts(self.model) else { throw Failure.model }
        if mode == .text {
            guard !question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty,
                  question.utf8.count <= 8000,
                  !question.unicodeScalars.contains(where: {
                      CharacterSet.controlCharacters.contains($0) && $0.value != 10 && $0.value != 9
                  }) else { throw Failure.input }
        } else {
            guard LocalQuery.accepts(question) else { throw Failure.input }
        }
        let planningInstruction = """
        Parse one DE/EN trip question. JSON only: {"action":"distance|days|visits|longest|weather|unsupported","period":"","place":""}. Pick one action. Copy exact time phrase and place or empty strings. Never invent or omit filters. No answers.
        """
        let instruction = mode == .plan ? planningInstruction : (mode == .probe
            ? "Reply with exactly OK."
            : "Answer the user directly. You have no access to the user's location database or personal records. Only messages explicitly included in this request are available. Do not invent personal travel facts. If the question requires those records, explain that the local history search is required.")
        // Match the private gateway's conservative UTF-8 policy, not a tokenizer.
        if let contextBudget = policy?.contextBudget {
            let historyBytes = history.reduce(0) { $0 + $1.question.utf8.count + $1.answer.utf8.count + 64 }
            let reserve = 256 + 2 * 32 + instruction.utf8.count + question.utf8.count + historyBytes
            let remaining = contextBudget - reserve
            guard remaining > 0 else { throw Failure.context }
            self.limit = min(ceiling, remaining)
        } else { self.limit = ceiling }
        let user = ["role":"user","content":question]
        let conversation = history.flatMap { pair in
            [["role":"user","content":pair.question],["role":"assistant","content":pair.answer]]
        } + [user]
        var body: [String:Any] = ["model":self.model]
        if provider == .anthropic {
            url = base.appendingPathComponent("messages")
            body["system"] = instruction
            body["messages"] = conversation
            body["max_tokens"] = self.limit
        } else {
            url = base.appendingPathComponent("chat/completions")
            body["messages"] = [["role":"system","content":instruction]] + conversation
            body[provider == .openAI ? "max_completion_tokens" : "max_tokens"] = self.limit
        }
        if let sampling {
            body["temperature"] = sampling.temperature
            body["top_p"] = sampling.topP
        }
        if mode != .plan {
            body["stream"] = true
            if provider == .openAI || provider == .ollama { body["stream_options"] = ["include_usage":true] }
        }
        payload = try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys,.withoutEscapingSlashes])
    }

    public func headers(key: String) throws -> [String:String] {
        guard key.utf8.count < 2048, key.utf8.allSatisfy({ (33...126).contains($0) }),
              provider.custom || !key.isEmpty else { throw Failure.input }
        if provider == .anthropic { return ["x-api-key":key,"anthropic-version":"2023-06-01"] }
        return key.isEmpty ? [:] : ["Authorization":"Bearer " + key]
    }

    private func object(_ data: Data) throws -> [String:Any] {
        guard data.count <= 1_048_576, let obj = try JSONSerialization.jsonObject(with:data) as? [String:Any] else { throw Failure.response }
        return obj
    }
    public func modelCatalog(_ data: Data) throws -> [ProviderModel] {
        guard let list = try object(data)["data"] as? [[String:Any]] else { throw Failure.response }
        var entries: [String:ProviderModel] = [:]
        var conflicts = Set<String>()
        for item in list {
            guard let id = item["id"] as? String, id.count <= 160, LocalQuery.accepts(id) else { continue }
            let entry = ProviderModel(id:id, entry:item, custom:provider.custom)
            if let old = entries[id], old != entry { conflicts.insert(id) }
            entries[id] = entry
        }
        // Duplicated contradictory capability metadata is not authoritative.
        return entries.values.map { entry in
            conflicts.contains(entry.id) ? ProviderModel(id:entry.id, entry:[:], custom:false) : entry
        }.sorted { $0.id < $1.id }
    }
    public func models(_ data: Data) throws -> [String] {
        try modelCatalog(data).map(\.id)
    }

    public func plan(_ data: Data, question: String) throws -> (LocalQuery,Int?) {
        guard mode == .plan else { throw Failure.response }
        let obj = try object(data)
        let text: String?
        if provider == .anthropic {
            text = (obj["content"] as? [[String:Any]])?.first?["text"] as? String
        } else {
            let item = (obj["choices"] as? [[String:Any]])?.first
            text = (item?["message"] as? [String:Any])?["content"] as? String
        }
        guard let text, text.utf8.count <= 2048 else { throw Failure.response }
        let values = try JSONDecoder().decode([String:String].self, from:Data(text.utf8))
        guard values.count == 3, let action = values["action"], let period = values["period"], let place = values["place"]
        else { throw Failure.response }
        if action == "unsupported" { throw Failure.unsupported }
        guard let query = LocalQuery.validated(question: question, action: action, period: period, place: place)
        else { throw Failure.response }
        let usage = obj["usage"] as? [String:Any]
        var tokens = usage?["total_tokens"] as? Int
        if let input = usage?["input_tokens"] as? Int, let output = usage?["output_tokens"] as? Int,
           (0...1000000).contains(input), (0...1000000).contains(output) { tokens = input + output }
        return (query, tokens.flatMap { (0...2000000).contains($0) ? $0 : nil })
    }
}

/// Incremental SSE parser. Only decoded text deltas reach the caller. A clean
/// protocol terminal event is required; EOF alone is not a successful response.
public struct ProviderStreamDecoder: Sendable {
    public struct Delta: Sendable {
        public var text: String = ""
        public var inputTokens: Int?
        public var outputTokens: Int?
        public var finished: Bool = false
        public var finishReason: String?
    }
    private var lines: [String] = []
    private var size = 0
    private var ended = false
    public init() {}

    private static func token(_ value:Any?) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              let count = Int(exactly:number.doubleValue), (0...2_000_000).contains(count) else { return nil }
        return count
    }

    public mutating func consume(_ line: String, provider: AIProvider) throws -> Delta? {
        guard !ended else { return nil }
        if line.hasPrefix("data:") {
            let payload = String(line.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            size += payload.utf8.count
            guard size <= 1_048_576 else { throw ProviderRequest.Failure.response }
            lines.append(payload)
            return nil
        }
        guard line.isEmpty, !lines.isEmpty else { return nil }
        let payload = lines.joined(separator: "\n")
        lines.removeAll(keepingCapacity: true)
        size = 0
        if payload == "[DONE]" {
            guard provider != .anthropic else { throw ProviderRequest.Failure.response }
            ended = true
            return Delta(finished: true)
        }
        guard let obj = try? JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String:Any],
              obj["error"] == nil else { throw ProviderRequest.Failure.response }
        var delta = Delta()
        if provider == .anthropic {
            switch obj["type"] as? String {
            case "error": throw ProviderRequest.Failure.response
            case "message_start":
                let message = obj["message"] as? [String:Any]
                delta.inputTokens = Self.token((message?["usage"] as? [String:Any])?["input_tokens"])
            case "content_block_delta":
                delta.text = (obj["delta"] as? [String:Any])?["text"] as? String ?? ""
            case "message_delta":
                delta.outputTokens = Self.token((obj["usage"] as? [String:Any])?["output_tokens"])
                delta.finishReason = (obj["delta"] as? [String:Any])?["stop_reason"] as? String
            case "message_stop": delta.finished = true
            default: break
            }
        } else {
            let choice = (obj["choices"] as? [[String:Any]])?.first
            delta.text = (choice?["delta"] as? [String:Any])?["content"] as? String ?? ""
            delta.finishReason = choice?["finish_reason"] as? String
            let usage = obj["usage"] as? [String:Any]
            delta.inputTokens = Self.token(usage?["prompt_tokens"])
            delta.outputTokens = Self.token(usage?["completion_tokens"])
        }
        delta.inputTokens = delta.inputTokens.flatMap { (0...2_000_000).contains($0) ? $0 : nil }
        delta.outputTokens = delta.outputTokens.flatMap { (0...2_000_000).contains($0) ? $0 : nil }
        if let reason = delta.finishReason,
           !["stop","length","content_filter","tool_calls","function_call","end_turn","max_tokens","stop_sequence","tool_use","pause_turn","refusal"].contains(reason) {
            delta.finishReason = "other"
        }
        if delta.finished { ended = true }
        return delta
    }
}

/// Byte-level SSE framing with bounded memory. UTF-8 is decoded only at
/// complete line boundaries, so arbitrary TCP/chunk fragmentation is safe.
public struct ProviderSSEFramer: Sendable {
    private var line = Data()
    private var decoder = ProviderStreamDecoder()
    private var previousCR = false
    private var firstLine = true
    public private(set) var receivedBytes = 0
    public private(set) var finished = false
    public init() {}

    public mutating func consume(_ byte: UInt8, provider:AIProvider) throws -> ProviderStreamDecoder.Delta? {
        guard !finished else { return nil }
        receivedBytes += 1
        guard receivedBytes <= 2_097_152 else { throw ProviderRequest.Failure.response }
        if previousCR {
            previousCR = false
            if byte == 10 { return nil }
        }
        guard byte == 10 || byte == 13 else {
            guard line.count < 1_048_576 else { throw ProviderRequest.Failure.response }
            line.append(byte)
            return nil
        }
        previousCR = byte == 13
        guard var value = String(data:line,encoding:.utf8) else { throw ProviderRequest.Failure.response }
        line.removeAll(keepingCapacity:true)
        if firstLine && value.hasPrefix("\u{FEFF}") { value.removeFirst() }
        firstLine = false
        let delta = try decoder.consume(value,provider:provider)
        if delta?.finished == true { finished = true }
        return delta
    }

    public func requireComplete() throws {
        guard finished else { throw ProviderRequest.Failure.response }
    }
}
