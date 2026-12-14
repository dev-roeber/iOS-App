import Foundation
import Security
import LH2GPXCore

enum ProviderAccess {
    static let enabledKey = "ai.enabled"
    static let choiceKey = "ai.provider"
    static let budgetKey = "ai.outputLimit"
    static let grantKey = "ai.questionGrant"
    static let usageKey = "ai.lastTokens"
    static let textBudgetKey = "ai.textOutputLimit"
    static let telemetryKey = "ai.telemetry.v1"
    private static var telemetryRevision = UUID()
    nonisolated struct Metric: Codable, Identifiable, Sendable {
        var id = UUID()
        var date = Date()
        let provider: String
        let stage: String
        var http: Int?
        var seconds: Double = 0
        var firstText: Double?
        var inputTokens: Int?
        var outputTokens: Int?
        var sentBytes: Int = 0
        var receivedBytes: Int = 0
        var result: String = ""
        var finishReason: String?
    }
    static func metrics() -> [Metric] {
        guard let data = UserDefaults.standard.data(forKey: telemetryKey),
              let entries = try? JSONDecoder().decode([Metric].self, from: data) else { return [] }
        return entries
    }
    private static func record(_ metric: Metric) {
        let cutoff = Date().addingTimeInterval(-30 * 86400)
        let entries = Array(([metric] + metrics()).filter { $0.date >= cutoff }.prefix(100))
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: telemetryKey)
        }
    }
    static func clearMetrics() { telemetryRevision = UUID(); UserDefaults.standard.removeObject(forKey: telemetryKey) }
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var provider: AIProvider { AIProvider(rawValue: UserDefaults.standard.string(forKey: choiceKey) ?? "") ?? .apple }
    static func serverKey(_ p: AIProvider) -> String { "ai.server." + p.rawValue }
    static func modelKey(_ p: AIProvider) -> String { "ai.model." + p.rawValue }

    static func request(_ question: String? = nil, mode: ProviderRequest.Mode = .plan) throws -> ProviderRequest {
        let defaults = UserDefaults.standard
        let p = provider
        guard enabled, p != .apple else { throw Failure.disabled }
        return try ProviderRequest(provider:p, server:defaults.string(forKey:serverKey(p)) ?? "",
                                   model:defaults.string(forKey:modelKey(p)) ?? "", question:question,
                                   limit: mode == .plan ? (defaults.object(forKey:budgetKey) as? Int ?? 128) : (defaults.object(forKey:textBudgetKey) as? Int ?? 4096), mode:mode)
    }

    private static let service = "de.roeber.LH2GPXWrapper.ai"
    private static func attributes(_ account: String) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:service,kSecAttrAccount as String:account]
    }
    static func save(_ value: String, for request: ProviderRequest) throws {
        guard !value.isEmpty else { throw Failure.key }
        _ = try request.headers(key:value)
        let query = attributes(request.account)
        let fields: [String:Any] = [kSecValueData as String:Data(value.utf8),
                                     kSecAttrAccessible as String:kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        let result = SecItemUpdate(query as CFDictionary,fields as CFDictionary)
        if result == errSecItemNotFound {
            guard SecItemAdd(query.merging(fields) { $1 } as CFDictionary,nil) == errSecSuccess else { throw Failure.key }
        } else if result != errSecSuccess { throw Failure.key }
        revoke()
    }
    static func remove(_ account: String? = nil) throws {
        var query = attributes(account ?? "")
        if account == nil { query.removeValue(forKey:kSecAttrAccount as String) }
        let status = SecItemDelete(query as CFDictionary)
        revoke()
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.key }
    }
    static func clearAll() {
        try? remove()
        clearMetrics()
        for p in AIProvider.allCases {
            for k in [serverKey(p),modelKey(p)] { UserDefaults.standard.removeObject(forKey:k) }
        }
        for k in [choiceKey,enabledKey,budgetKey,usageKey,textBudgetKey,telemetryKey] { UserDefaults.standard.removeObject(forKey:k) }
    }
    static func revoke() {
        UserDefaults.standard.removeObject(forKey:grantKey)
        UserDefaults.standard.set(UUID().uuidString,forKey:"ai.grantRevision")
    }
    static func sessionScope(_ request: ProviderRequest) -> String {
        request.scope + "#" + (UserDefaults.standard.string(forKey:"ai.grantRevision") ?? "")
    }
    private static func key(_ account: String) throws -> String {
        var query = attributes(account)
        query[kSecReturnData as String] = true
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary,&item)
        if status == errSecItemNotFound { return "" }
        guard status == errSecSuccess, let data = item as? Data, let key = String(data:data,encoding:.utf8) else { throw Failure.key }
        return key
    }

    enum Failure: Error {
        case disabled, key, network, http(Int), invalidResponse
    }
    static func explanation(_ error: Error) -> String {
        let de = Locale.current.language.languageCode == .german
        if let failure = error as? Failure {
            switch failure {
            case .disabled: return de ? "Konfiguration geändert oder KI deaktiviert." : "Configuration changed or AI disabled."
            case .key: return de ? "API-Schlüssel fehlt oder Schlüsselbund nicht zugänglich." : "API key missing or Keychain unavailable."
            case .network: return de ? "Antwort überschreitet das Größenlimit." : "Response exceeds size limit."
            case .invalidResponse: return de ? "Ungültige HTTP-Antwort." : "Invalid HTTP response."
            case .http(let code):
                switch code {
                case 401,403: return de ? "HTTP \(code) · Authentifizierung oder Berechtigung." : "HTTP \(code) · Authentication or permission."
                case 429: return de ? "HTTP 429 · Anbieter ausgelastet oder Rate-Limit." : "HTTP 429 · Provider busy or rate limited."
                default: return "HTTP \(code)"
                }
            }
        }
        if error is CancellationError { return de ? "Abgebrochen." : "Cancelled." }
        if let failure = error as? ProviderRequest.Failure {
            switch failure {
            case .endpoint: return de ? "Ungültige HTTPS-Adresse." : "Invalid HTTPS endpoint."
            case .model: return de ? "Modell-ID fehlt oder ist ungültig." : "Missing or invalid model ID."
            case .input: return de ? "Anfrage überschreitet das Eingabelimit oder enthält ungültige Zeichen." : "Input exceeds limits or contains invalid characters."
            case .unsupported: return de ? "Anfrage nicht durch lokale Abfragewerkzeuge darstellbar." : "Query not supported by local tools."
            case .response: break
            }
        }
        if error is ProviderRequest.Failure || error is DecodingError {
            return de ? "KI-Ausgabe passt nicht zum erwarteten Abfrageformat." : "AI output does not match the query format."
        }
        if let error = error as? URLError {
            switch error.code {
            case .timedOut: return de ? "Zeitlimit überschritten." : "Request timed out."
            case .cannotFindHost, .dnsLookupFailed: return de ? "DNS-Auflösung fehlgeschlagen." : "DNS resolution failed."
            case .secureConnectionFailed, .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid: return de ? "TLS/Zertifikat fehlgeschlagen." : "TLS/certificate failed."
            case .notConnectedToInternet, .cannotConnectToHost, .networkConnectionLost: return de ? "Netzwerkverbindung fehlgeschlagen." : "Network connection failed."
            case .cancelled: return de ? "Abgebrochen." : "Cancelled."
            default: return "URLSession \(error.code.rawValue)"
            }
        }
        return de ? "Verarbeitung fehlgeschlagen." : "Processing failed."
    }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }
    private static func transport(_ spec: ProviderRequest) throws -> (URLRequest, URLSession) {
        guard try request().account == spec.account else { throw Failure.disabled }
        let secret = try key(spec.account)
        guard !secret.isEmpty || spec.provider.custom else { throw Failure.key }
        var req = URLRequest(url:spec.url)
        req.httpMethod = spec.payload == nil ? "GET" : "POST"
        req.httpBody = spec.payload
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        if spec.streaming { req.setValue("text/event-stream",forHTTPHeaderField:"Accept") }
        for (field, value) in try spec.headers(key:secret) { req.setValue(value,forHTTPHeaderField:field) }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = spec.streaming ? 600 : 180
        return (req, URLSession(configuration:config, delegate:NoRedirect(), delegateQueue:nil))
    }

    static func perform<T>(_ spec: ProviderRequest, validate: (Data) throws -> T) async throws -> T {
        var metric = Metric(provider: spec.provider.rawValue, stage: spec.payload == nil ? "models" : "plan")
        let start = ContinuousClock.now
        let scope = sessionScope(spec)
        metric.sentBytes = spec.payload?.count ?? 0
        let revision = telemetryRevision
        defer { metric.seconds = elapsed(start); if revision == telemetryRevision { record(metric) } }
        do {
            let (req, session) = try transport(spec)
            defer { session.invalidateAndCancel() }
            let (bytes,response) = try await session.bytes(for:req)
            guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
            metric.http = http.statusCode
            guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
            var data = Data()
            for try await byte in bytes {
                try Task.checkCancellation()
                if metric.receivedBytes.isMultiple(of:4096) {
                    guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
                }
                metric.receivedBytes += 1
                guard data.count < 1048576 else { throw Failure.network }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
            if let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let usage = obj["usage"] as? [String:Any] {
                metric.inputTokens = (usage["prompt_tokens"] as? Int ?? usage["input_tokens"] as? Int).flatMap { (0...2_000_000).contains($0) ? $0 : nil }
                metric.outputTokens = (usage["completion_tokens"] as? Int ?? usage["output_tokens"] as? Int).flatMap { (0...2_000_000).contains($0) ? $0 : nil }
            }
            let result = try validate(data)
            metric.result = "OK"
            return result
        } catch {
            metric.result = explanation(error)
            throw error
        }
    }

    private static func elapsed(_ start: ContinuousClock.Instant) -> Double {
        let parts = start.duration(to: .now).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// The caller receives actual provider deltas, never simulated character animation.
    static func stream(_ spec: ProviderRequest, onDelta: (String) -> Void) async throws -> String? {
        guard spec.streaming else { throw Failure.invalidResponse }
        var metric = Metric(provider:spec.provider.rawValue, stage:spec.mode.rawValue)
        let start = ContinuousClock.now
        let scope = sessionScope(spec)
        metric.sentBytes = spec.payload?.count ?? 0
        let revision = telemetryRevision
        defer { metric.seconds = elapsed(start); if revision == telemetryRevision { record(metric) } }
        do {
            let (req, session) = try transport(spec)
            defer { session.invalidateAndCancel() }
            let (bytes,response) = try await session.bytes(for:req)
            guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
            metric.http = http.statusCode
            guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
            guard http.value(forHTTPHeaderField:"Content-Type")?.lowercased().contains("text/event-stream") == true else { throw Failure.invalidResponse }
            var decoder = ProviderStreamDecoder()
            var text = ""
            var line = Data()
            var finished = false
            for try await byte in bytes {
                try Task.checkCancellation()
                if byte == 10 || metric.receivedBytes.isMultiple(of:4096) {
                    guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
                }
                metric.receivedBytes += 1
                guard metric.receivedBytes <= 2_097_152 else { throw Failure.network }
                if byte != 10 { line.append(byte); continue }
                if line.last == 13 { line.removeLast() }
                guard let value = String(data:line, encoding:.utf8) else { throw Failure.invalidResponse }
                line.removeAll(keepingCapacity:true)
                if let delta = try decoder.consume(value, provider:spec.provider) {
                    if let input = delta.inputTokens { metric.inputTokens = input }
                    if let output = delta.outputTokens { metric.outputTokens = output }
                    if let reason = delta.finishReason { metric.finishReason = reason }
                    if !delta.text.isEmpty {
                        if metric.firstText == nil { metric.firstText = elapsed(start) }
                        text += delta.text
                        onDelta(delta.text)
                    }
                    if delta.finished { finished = true; break }
                }
            }
            guard finished, !text.isEmpty else { throw Failure.invalidResponse }
            try Task.checkCancellation()
            guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
            let incomplete = metric.finishReason.map { !["stop","end_turn","stop_sequence"].contains($0) } ?? false
            if spec.mode == .probe && (incomplete || text.trimmingCharacters(in:.whitespacesAndNewlines).uppercased() != "OK") {
                throw ProviderRequest.Failure.response
            }
            metric.result = incomplete ? "Incomplete" : "OK"
            return incomplete ? metric.finishReason : nil
        } catch {
            metric.result = explanation(error)
            throw error
        }
    }
}
