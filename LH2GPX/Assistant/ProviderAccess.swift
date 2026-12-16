import Foundation
import Security
import LH2GPXCore
import Observation
import CryptoKit

enum ProviderAccess {
    static let enabledKey = "ai.enabled"
    static let choiceKey = "ai.provider"
    static let budgetKey = "ai.outputLimit"
    static let grantKey = "ai.questionGrant"
    static let usageKey = "ai.lastTokens"
    static let textBudgetKey = "ai.textOutputLimit"
    static let appleBudgetKey = "ai.appleOutputLimit"
    static let telemetryKey = "ai.telemetry.v1"
    private static var telemetryRevision = UUID()
    typealias Metric = AIDiagnosticSample
    static let runtime = Runtime()
    @Observable final class Runtime {
        private(set) var catalog: [ProviderModel] = []
        private(set) var catalogAccount: String?
        private(set) var catalogDate: Date?
        private(set) var active: [UUID:Metric] = [:]
        @ObservationIgnored private var sessions: [UUID:URLSession] = [:]
        func updateCatalog(_ models: [ProviderModel], account: String) {
            catalog = models
            catalogAccount = account
            catalogDate = .now
        }
        func capability(account: String, model: String) -> ProviderModel? {
            guard catalogAccount == account else { return nil }
            return catalog.first { $0.id == model }
        }
        func clearCatalog() { catalog = []; catalogAccount = nil; catalogDate = nil }
        func update(_ metric: Metric) { active[metric.id] = metric }
        func register(_ session:URLSession,id:UUID) { sessions[id] = session }
        func end(_ id: UUID) { active.removeValue(forKey:id); sessions.removeValue(forKey:id) }
        func cancelNetwork() {
            for session in sessions.values { session.invalidateAndCancel() }
            sessions.removeAll()
        }
    }
    static func metrics() -> [Metric] {
        guard let data = UserDefaults.standard.data(forKey: telemetryKey),
              let entries = try? JSONDecoder().decode([Metric].self, from: data) else { return [] }
        return entries
    }
    private static func record(_ metric: Metric) {
        let entries = AIDiagnosticSample.retained([metric] + metrics())
        if let data = try? JSONEncoder().encode(entries) {
            UserDefaults.standard.set(data, forKey: telemetryKey)
        }
    }
    static func clearMetrics() { telemetryRevision = UUID(); UserDefaults.standard.removeObject(forKey: telemetryKey) }
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var provider: AIProvider { AIProvider(rawValue: UserDefaults.standard.string(forKey: choiceKey) ?? "") ?? .apple }
    static func serverKey(_ p: AIProvider) -> String { "ai.server." + p.rawValue }
    static func modelKey(_ p: AIProvider) -> String { "ai.model." + p.rawValue }
    static func samplingKey(_ p: AIProvider) -> String { "ai.sampling." + p.rawValue }
    static func temperatureKey(_ p: AIProvider) -> String { "ai.temperature." + p.rawValue }
    static func topPKey(_ p: AIProvider) -> String { "ai.topP." + p.rawValue }

    static func request(_ question: String? = nil, mode: ProviderRequest.Mode = .plan, history: [FreeChatPair] = [], diagnostics: Bool = false) throws -> ProviderRequest {
        let defaults = UserDefaults.standard
        let p = provider
        guard enabled, p != .apple else { throw Failure.disabled }
        let base = try ProviderRequest(provider:p, server:defaults.string(forKey:serverKey(p)) ?? "",
                                       model:defaults.string(forKey:modelKey(p)) ?? "")
        let capability = runtime.capability(account:base.account,model:base.model)
        let sampling: ProviderSampling? = mode == .text && capability?.samplingSupported == true && defaults.bool(forKey:samplingKey(p))
            ? try ProviderSampling(temperature:defaults.object(forKey:temperatureKey(p)) as? Double ?? 0.7,
                                   topP:defaults.object(forKey:topPKey(p)) as? Double ?? 0.9) : nil
        return try ProviderRequest(provider:p, server:base.base.absoluteString,
                                   model:defaults.string(forKey:modelKey(p)) ?? "", question:question,
                                   limit: mode == .plan ? (defaults.object(forKey:budgetKey) as? Int ?? 128) : (defaults.object(forKey:textBudgetKey) as? Int ?? 4096), mode:mode,
                                   capabilities:capability,history:history,sampling:sampling,diagnostics:diagnostics)
    }

    static func modelTag(_ spec: ProviderRequest) -> String {
        let defaults = UserDefaults.standard
        let salt = defaults.string(forKey:"ai.statsSalt") ?? UUID().uuidString
        defaults.set(salt,forKey:"ai.statsSalt")
        return SHA256.hash(data:Data((salt + "|" + spec.account + "|" + spec.model).utf8))
            .map { String(format:"%02x",$0) }.joined()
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
        runtime.clearCatalog()
        revoke()
    }
    static func remove(_ account: String? = nil) throws {
        var query = attributes(account ?? "")
        if account == nil { query.removeValue(forKey:kSecAttrAccount as String) }
        let status = SecItemDelete(query as CFDictionary)
        runtime.clearCatalog()
        revoke()
        guard status == errSecSuccess || status == errSecItemNotFound else { throw Failure.key }
    }
    static func clearAll() throws {
        try remove()
        clearMetrics()
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("ai.cost.") || key == "ai.statsSalt" {
            defaults.removeObject(forKey:key)
        }
        for p in AIProvider.allCases {
            for k in [serverKey(p),modelKey(p),samplingKey(p),temperatureKey(p),topPKey(p)] { UserDefaults.standard.removeObject(forKey:k) }
        }
        for k in [choiceKey,enabledKey,budgetKey,usageKey,textBudgetKey,appleBudgetKey,telemetryKey] { UserDefaults.standard.removeObject(forKey:k) }
    }
    static func revoke() {
        runtime.cancelNetwork()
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
                case 400: return de ? "HTTP 400 · Anbieter hat die Anfrage abgelehnt. Modell, Antwortlimit und Gateway-Kontextbudget prüfen." : "HTTP 400 · Provider rejected the request. Check model, output limit and gateway context budget."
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
            case .context: return de ? "Eingabe passt nicht in das gemeldete Gateway-Kontextbudget." : "Input exceeds the reported gateway context budget."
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

    static func perform<T>(_ spec: ProviderRequest, diagnostic: Bool = false, validate: (Data) throws -> T) async throws -> T {
        var metric = Metric(provider: spec.provider.rawValue, stage: spec.diagnostics ? "serverDiagnostics" : (spec.payload == nil ? "models" : (diagnostic ? "planProbe" : "plan")))
        if spec.payload != nil { metric.modelTag = modelTag(spec) }
        let start = ContinuousClock.now
        let scope = sessionScope(spec)
        let revision = telemetryRevision
        metric.result = "Connecting"
        runtime.update(metric)
        defer { runtime.end(metric.id); metric.seconds = elapsed(start); if revision == telemetryRevision { record(metric) } }
        do {
            let (req, session) = try transport(spec)
            runtime.register(session,id:metric.id)
            metric.sentBytes = req.httpBody?.count ?? 0
            runtime.update(metric)
            defer { session.invalidateAndCancel() }
            let state = NetworkProgress(metric)
            let data = try await readBody(req,session:session,progress:{ http,count in
                guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
                state.metric.http = http; state.metric.receivedBytes = count
                state.metric.result = "Receiving"; state.metric.seconds = elapsed(start)
                runtime.update(state.metric)
            })
            metric = state.metric
            try Task.checkCancellation()
            guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
            if let obj = try? JSONSerialization.jsonObject(with:data) as? [String:Any], let usage = obj["usage"] as? [String:Any] {
                metric.inputTokens = (usage["prompt_tokens"] as? Int ?? usage["input_tokens"] as? Int).flatMap { (0...2_000_000).contains($0) ? $0 : nil }
                metric.outputTokens = (usage["completion_tokens"] as? Int ?? usage["output_tokens"] as? Int).flatMap { (0...2_000_000).contains($0) ? $0 : nil }
            }
            metric.result = "Validating"
            runtime.update(metric)
            let result = try validate(data)
            metric.result = "OK"
            return result
        } catch {
            metric = runtime.active[metric.id] ?? metric
            metric.result = explanation(error)
            throw error
        }
    }

    private final class NetworkProgress {
        var metric: Metric
        init(_ value:Metric) { metric = value }
    }

    @concurrent
    private static func readBody(_ req:URLRequest,session:URLSession,
                                 progress:@MainActor @Sendable (Int,Int) throws -> Void) async throws -> Data {
        let (bytes,response) = try await session.bytes(for:req)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        try await progress(http.statusCode,0)
        guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
        var data = Data()
        var last = ContinuousClock.now
        for try await byte in bytes {
            guard data.count < 1_048_576 else { throw Failure.network }
            data.append(byte)
            if data.count.isMultiple(of:4096) {
                try Task.checkCancellation()
                if last.duration(to:.now) >= .milliseconds(250) { try await progress(http.statusCode,data.count); last = .now }
            }
        }
        try Task.checkCancellation()
        try await progress(http.statusCode,data.count)
        return data
    }

    struct ChatTrace {
        fileprivate let started = ContinuousClock.now
        fileprivate let revision: UUID
        fileprivate let id = UUID()
    }
    static func beginChat() -> ChatTrace { ChatTrace(revision:telemetryRevision) }
    static func finishChat(_ trace: ChatTrace, provider: String, route: String, result: String) {
        guard trace.revision == telemetryRevision else { return }
        var metric = Metric(provider:provider,stage:"chat")
        metric.id = trace.id
        metric.seconds = elapsed(trace.started)
        metric.route = route
        metric.result = result
        record(metric)
    }

    static var configurationRevision: String { UserDefaults.standard.string(forKey:"ai.grantRevision") ?? "" }
    static var metricsRevision: UUID { telemetryRevision }
    static func finishLocalStream(_ metric: Metric, revision: UUID) {
        runtime.end(metric.id)
        if revision == telemetryRevision { record(metric) }
    }
    nonisolated static func elapsed(_ start: ContinuousClock.Instant) -> Double {
        let parts = start.duration(to: .now).components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }

    /// The caller receives actual provider deltas, never simulated character animation.
    static func stream(_ spec: ProviderRequest, onDelta: @escaping @MainActor @Sendable (String) -> Void) async throws -> String? {
        guard spec.streaming else { throw Failure.invalidResponse }
        var metric = Metric(provider:spec.provider.rawValue, stage:spec.mode.rawValue)
        metric.modelTag = modelTag(spec)
        let start = ContinuousClock.now
        let scope = sessionScope(spec)
        let revision = telemetryRevision
        metric.result = "Connecting"
        runtime.update(metric)
        defer { runtime.end(metric.id); metric.seconds = elapsed(start); if revision == telemetryRevision { record(metric) } }
        do {
            let (req, session) = try transport(spec)
            runtime.register(session,id:metric.id)
            metric.sentBytes = req.httpBody?.count ?? 0
            runtime.update(metric)
            defer { session.invalidateAndCancel() }
            let initial = metric
            let result = try await readStream(req,session:session,spec:spec,initial:initial,start:start,
                update:{ value,delta in
                    guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
                    runtime.update(value)
                    if !delta.isEmpty { onDelta(delta) }
                })
            metric = result
            try Task.checkCancellation()
            guard sessionScope(spec) == scope, try request().account == spec.account else { throw Failure.disabled }
            let incomplete = metric.finishReason.map { !["stop","end_turn","stop_sequence"].contains($0) } ?? false
            if spec.mode == .probe && incomplete {
                throw ProviderRequest.Failure.response
            }
            metric.result = incomplete ? "Incomplete" : "OK"
            return incomplete ? metric.finishReason : nil
        } catch {
            metric = runtime.active[metric.id] ?? metric
            metric.result = explanation(error)
            throw error
        }
    }
    @concurrent
    private static func readStream(_ req:URLRequest,session:URLSession,spec:ProviderRequest,initial:Metric,
                                   start:ContinuousClock.Instant,
                                   update:@MainActor @Sendable (Metric,String) throws -> Void) async throws -> Metric {
        var metric = initial
        let (bytes,response) = try await session.bytes(for:req)
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        metric.http = http.statusCode; metric.result = "Receiving"; metric.seconds = elapsed(start)
        try await update(metric,"")
        guard http.statusCode == 200 else { throw Failure.http(http.statusCode) }
        guard http.value(forHTTPHeaderField:"Content-Type")?.lowercased().contains("text/event-stream") == true else { throw Failure.invalidResponse }
        var framer = ProviderSSEFramer()
        var text = "", pending = ""
        var last = ContinuousClock.now
        for try await byte in bytes {
            metric.receivedBytes += 1
            guard metric.receivedBytes <= 2_097_152 else { throw Failure.network }
            if metric.receivedBytes.isMultiple(of:4096) { try Task.checkCancellation() }
            if let delta = try framer.consume(byte,provider:spec.provider) {
                if let input = delta.inputTokens { metric.inputTokens = input }
                if let output = delta.outputTokens { metric.outputTokens = output }
                if let reason = delta.finishReason { metric.finishReason = reason }
                if !delta.text.isEmpty {
                    text += delta.text; pending += delta.text
                    let first = metric.firstText == nil
                    if first { metric.firstText = elapsed(start); metric.result = "Streaming" }
                    if first || pending.utf8.count >= 4096 || last.duration(to:.now) >= .milliseconds(100) {
                        metric.seconds = elapsed(start); try await update(metric,pending); pending = ""; last = .now
                    }
                }
                if delta.finished { break }
            }
            if metric.receivedBytes.isMultiple(of:4096), last.duration(to:.now) >= .milliseconds(250) {
                metric.seconds = elapsed(start); try await update(metric,pending); pending = ""; last = .now
            }
        }
        try framer.requireComplete()
        try Task.checkCancellation()
        guard !text.isEmpty else { throw Failure.invalidResponse }
        if spec.mode == .probe && text.trimmingCharacters(in:.whitespacesAndNewlines).uppercased() != "OK" { throw ProviderRequest.Failure.response }
        metric.seconds = elapsed(start)
        try await update(metric,pending)
        return metric
    }

}
