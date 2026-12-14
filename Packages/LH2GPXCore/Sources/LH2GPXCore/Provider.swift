import Foundation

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

public struct ProviderRequest: Sendable {
    public enum Failure: Error { case endpoint, model, input, response }
    public let provider: AIProvider
    public let base: URL
    public let url: URL
    public let model: String
    public let payload: Data?
    public let limit: Int
    public var account: String { provider.rawValue + "|" + base.absoluteString }
    public var scope: String { account + "|" + model + "|" + String(limit) }

    public init(provider: AIProvider, server: String, model: String, question: String? = nil, limit: Int = 128) throws {
        let address = (provider.custom ? server : provider.base).trimmingCharacters(in: .whitespacesAndNewlines)
        guard provider != .apple, address.count < 512, !address.contains("\\"),
              let components = URLComponents(string: address), components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty, components.user == nil, components.password == nil,
              components.query == nil, components.fragment == nil, !components.percentEncodedPath.contains("%"),
              !components.path.split(separator: "/").contains(".."), let base = components.url else { throw Failure.endpoint }
        self.provider = provider
        self.base = base
        self.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        self.limit = min(256, max(64,limit))
        guard let question else {
            url = base.appendingPathComponent("models")
            payload = nil
            return
        }
        guard !self.model.isEmpty, self.model.count <= 160, LocalQuery.accepts(self.model) else { throw Failure.model }
        guard LocalQuery.accepts(question) else { throw Failure.input }
        let instruction = """
        Parse one DE/EN trip question. JSON only: {"action":"distance|days|visits|longest|weather|unsupported","period":"","place":""}. Pick one action. Copy exact time phrase and place or empty strings. Never invent or omit filters. No answers.
        """
        let user = ["role":"user","content":question]
        var body: [String:Any] = ["model":self.model]
        if provider == .anthropic {
            url = base.appendingPathComponent("messages")
            body["system"] = instruction
            body["messages"] = [user]
            body["max_tokens"] = self.limit
        } else {
            url = base.appendingPathComponent("chat/completions")
            body["messages"] = [["role":"system","content":instruction],user]
            body[provider == .openAI ? "max_completion_tokens" : "max_tokens"] = self.limit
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
    public func models(_ data: Data) throws -> [String] {
        guard let list = try object(data)["data"] as? [[String:Any]] else { throw Failure.response }
        return Set(list.compactMap { $0["id"] as? String }.filter { $0.count <= 160 && LocalQuery.accepts($0) }).sorted()
    }

    public func plan(_ data: Data, question: String) throws -> (LocalQuery,Int?) {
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
        guard values.count == 3, let action = values["action"], let period = values["period"], let place = values["place"],
              let query = LocalQuery.validated(question: question, action: action, period: period, place: place)
        else { throw Failure.response }
        let usage = obj["usage"] as? [String:Any]
        var tokens = usage?["total_tokens"] as? Int
        if let input = usage?["input_tokens"] as? Int, let output = usage?["output_tokens"] as? Int,
           (0...1000000).contains(input), (0...1000000).contains(output) { tokens = input + output }
        return (query, tokens.flatMap { (0...2000000).contains($0) ? $0 : nil })
    }
}
