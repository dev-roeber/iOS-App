import Foundation
import Security
import LH2GPXCore

enum ProviderAccess {
    static let enabledKey = "ai.enabled"
    static let choiceKey = "ai.provider"
    static let budgetKey = "ai.outputLimit"
    static let grantKey = "ai.questionGrant"
    static let usageKey = "ai.lastTokens"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static var provider: AIProvider { AIProvider(rawValue: UserDefaults.standard.string(forKey: choiceKey) ?? "") ?? .apple }
    static func serverKey(_ p: AIProvider) -> String { "ai.server." + p.rawValue }
    static func modelKey(_ p: AIProvider) -> String { "ai.model." + p.rawValue }

    static func request(_ question: String? = nil) throws -> ProviderRequest {
        let defaults = UserDefaults.standard
        let p = provider
        guard enabled, p != .apple else { throw Failure.disabled }
        return try ProviderRequest(provider:p, server:defaults.string(forKey:serverKey(p)) ?? "",
                                   model:defaults.string(forKey:modelKey(p)) ?? "", question:question,
                                   limit:defaults.object(forKey:budgetKey) as? Int ?? 128)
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
        for p in AIProvider.allCases {
            for k in [serverKey(p),modelKey(p)] { UserDefaults.standard.removeObject(forKey:k) }
        }
        for k in [choiceKey,enabledKey,budgetKey,usageKey] { UserDefaults.standard.removeObject(forKey:k) }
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

    enum Failure: Error { case disabled, key, network, rejected }
    private final class NoRedirect: NSObject, URLSessionTaskDelegate {
        nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
    }
    static func perform(_ spec: ProviderRequest) async throws -> Data {
        guard try request().account == spec.account else { throw Failure.disabled }
        let secret = try key(spec.account)
        guard !secret.isEmpty || spec.provider.custom else { throw Failure.key }
        var req = URLRequest(url:spec.url)
        req.httpMethod = spec.payload == nil ? "GET" : "POST"
        req.httpBody = spec.payload
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        for (field, value) in try spec.headers(key:secret) { req.setValue(value,forHTTPHeaderField:field) }
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 35
        let session = URLSession(configuration:config, delegate:NoRedirect(), delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        let (bytes,response) = try await session.bytes(for:req)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { throw Failure.rejected }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 1048576 else { throw Failure.network }
            data.append(byte)
        }
        try Task.checkCancellation()
        return data
    }
}
