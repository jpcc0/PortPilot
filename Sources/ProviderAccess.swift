import Foundation
import Security
import CryptoKit

enum ProviderKind: String, Codable, CaseIterable {
    case unifi = "UniFi"
    case meraki = "Cisco Meraki"
    case mikrotik = "MikroTik"
    case omada = "TP-Link Omada"
    case aruba = "Aruba Central"
    case proxmox = "Proxmox VE"
    case tailscale = "Tailscale"
    case kubernetes = "Kubernetes / K3s"
    case homeAssistant = "Home Assistant"
}

enum ProviderIssue: Error, Equatable {
    case endpoint, scope, key, keychain, missing, changed, limit, format, transport
    case http(Int)

    // Never present a response body, URL, request or underlying error.
    var message: String {
        switch self {
        case .endpoint: return "Use a trusted HTTPS origin for this provider, with no path, sign-in details, query or fragment."
        case .scope: return "Check the required account, site or network identifiers. Enter only the identifiers."
        case .key: return "Enter the read-only credential without the authorization header or line breaks."
        case .keychain: return "Keychain unavailable. Unlock your login keychain and try again."
        case .missing: return "No saved profiles for this provider. Enter a profile name and save to Keychain first."
        case .changed: return "The saved profile changed. Load it again and check the destination."
        case .limit: return "This inventory exceeds the safety limit. Use a smaller scope or a filtered map export."
        case .format: return "Unexpected inventory format. Check the API version and profile scope."
        case .transport: return "Could not read the controller. Check the HTTPS destination, certificate trust and connection."
        case .http(300...399): return "Redirect blocked. Use the controller’s direct HTTPS origin."
        case .http(401), .http(403): return "Access denied. Check the read-only permissions and credential expiry."
        case .http(406): return "The server cannot return the requested summary. Check the API version."
        case .http(410): return "This page expired. Read the inventory again to start a fresh snapshot."
        case .http(429): return "Rate limit reached. Wait before requesting another snapshot."
        case .http(let status): return "The controller returned HTTP \(status). Check the API version and profile scope."
        }
    }
}

struct ProviderProfile: Codable, Equatable {
    static let merakiHosts = ["api.meraki.com", "api.meraki.ca", "api.meraki.in", "api.meraki.cn", "api.gov-meraki.com"]

    var kind: ProviderKind
    var origin: String
    var scope = ""
    var detail = ""
    var omadaAPIKey = false
    // Absent on per-provider Keychain entries from 1.2. Replacing a credential
    // starts a fresh comparison scope without hashing or storing the secret.
    var label: String?
    var revision: UUID?

    func inventoryScope(selection: String = "") -> String {
        var endpoint = URLComponents(string: origin)
        if endpoint?.port == 443 { endpoint?.port = nil }
        endpoint?.path = ""
        let policy = omadaAPIKey ? "api-key" : "default"
        let values = [kind.rawValue, endpoint?.string?.lowercased() ?? "", scope, detail,
                      policy, label ?? "", revision?.uuidString ?? "", selection]
        return "source-" + SHA256.hash(data: Data(values.joined(separator: "\0").utf8))
            .prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    init(_ kind: ProviderKind) {
        self.kind = kind
        switch kind {
        case .meraki: origin = "https://api.meraki.com"
        case .kubernetes: origin = ""; scope = "default"
        case .tailscale: origin = "https://api.tailscale.com"
        default: origin = ""
        }
    }

    static func identifier(_ s: String) -> Bool {
        (1...128).contains(s.utf8.count) && s != "." && s != ".." &&
            s.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) ||
                (97...122).contains($0) || [45, 46, 64, 95].contains($0) }
    }

    func validated() throws -> URLComponents {
        if let label {
            guard !label.isEmpty, label.count <= 50, label == clean(label) else { throw ProviderIssue.scope }
        }
        guard origin.utf8.count <= 300, origin.hasPrefix("https://"),
              !origin.contains("%"), !origin.contains("\\"),
              origin.utf8.allSatisfy({ (33...126).contains($0) }),
              var parts = URLComponents(string: origin), parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/", let host = parts.host?.lowercased(),
              !host.isEmpty, (1...65535).contains(parts.port ?? 443), parts.url != nil else {
            throw ProviderIssue.endpoint
        }
        let authority = String(origin.dropFirst(8).prefix { $0 != "/" })
        guard !authority.hasSuffix(":"), !authority.contains("@") else { throw ProviderIssue.endpoint }
        if host.contains(":") {
            var address = in6_addr()
            let literal = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
            guard authority.hasPrefix("["), inet_pton(AF_INET6, literal, &address) == 1 else { throw ProviderIssue.endpoint }
        } else {
            guard host.count <= 253, host.split(separator: ".", omittingEmptySubsequences: false).allSatisfy({ label in
                (1...63).contains(label.count) && label.first != "-" && label.last != "-" &&
                    label.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" }
            }) else { throw ProviderIssue.endpoint }
        }
        // Fixed cloud services cannot be redirected to arbitrary origins.
        switch kind {
        case .tailscale:
            guard host == "api.tailscale.com", (parts.port ?? 443) == 443 else { throw ProviderIssue.endpoint }
        case .meraki:
            guard Self.merakiHosts.contains(host), (parts.port ?? 443) == 443 else { throw ProviderIssue.endpoint }
        case .aruba:
            guard host.hasSuffix(".central.arubanetworks.com"), (parts.port ?? 443) == 443 else { throw ProviderIssue.endpoint }
        default: break
        }
        switch kind {
        case .unifi, .meraki, .omada:
            guard Self.identifier(scope) else { throw ProviderIssue.scope }
            if kind == .omada || (kind == .meraki && !detail.isEmpty) {
                guard Self.identifier(detail) else { throw ProviderIssue.scope }
            }
        case .mikrotik:
            guard Self.identifier(scope) else { throw ProviderIssue.scope }
        case .proxmox:
            let fields = scope.split(separator: "!", omittingEmptySubsequences: false)
            guard fields.count == 2, fields[0].contains("@"), fields.allSatisfy({ Self.identifier(String($0)) }) else {
                throw ProviderIssue.scope
            }
        case .aruba:
            guard detail.isEmpty || Self.identifier(detail) else { throw ProviderIssue.scope }
        case .kubernetes:
            guard (1...63).contains(scope.utf8.count), !scope.hasPrefix("-"), !scope.hasSuffix("-"),
                  scope.utf8.allSatisfy({ (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }) else {
                throw ProviderIssue.scope
            }
        case .tailscale, .homeAssistant: break
        }
        parts.path = ""
        return parts
    }
}

struct ProviderCredential: Codable, CustomStringConvertible, CustomDebugStringConvertible {
    var description: String { "Private controller credential" }
    var debugDescription: String { description }
    let profile: ProviderProfile
    private let secret: String

    init(profile: ProviderProfile, secret: String) throws {
        self.profile = profile
        self.secret = secret
        _ = try profile.validated()
        try checkKey()
    }

    private func checkKey() throws {
        guard (1...4096).contains(secret.utf8.count),
              secret.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }),
              profile.kind == .mikrotik || secret.utf8.allSatisfy({ (33...126).contains($0) }) else {
            throw ProviderIssue.key
        }
    }

    func homeAuthentication() throws -> String {
        guard profile.kind == .homeAssistant else { throw ProviderIssue.endpoint }
        try checkKey()
        let data = try JSONSerialization.data(withJSONObject: ["type": "auth", "access_token": secret])
        return String(decoding: data, as: UTF8.self)
    }

    // Callers supply individual path components, never URLs from the response.
    func request(_ path: [String], query: [URLQueryItem] = []) throws -> URLRequest {
        var parts = try profile.validated()
        try checkKey()
        guard !path.isEmpty, path.allSatisfy(ProviderProfile.identifier) else { throw ProviderIssue.format }
        parts.path = "/" + path.joined(separator: "/")
        parts.queryItems = query.isEmpty ? nil : query
        guard let url = parts.url else { throw ProviderIssue.endpoint }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 12)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(profile.kind == .kubernetes ? ProviderReader.tableType : "application/json",
                         forHTTPHeaderField: "Accept")
        let value: String
        switch profile.kind {
        case .homeAssistant: throw ProviderIssue.endpoint
        case .unifi:
            request.setValue(secret, forHTTPHeaderField: "X-API-Key")
            return request
        case .mikrotik:
            value = "Basic " + Data((profile.scope + ":" + secret).utf8).base64EncodedString()
        case .proxmox: value = "PVEAPIToken=" + profile.scope + "=" + secret
        case .omada where !profile.omadaAPIKey: value = "AccessToken=" + secret
        default: value = "Bearer " + secret
        }
        request.setValue(value, forHTTPHeaderField: "Authorization")
        return request
    }
}

enum ProviderKeychain {
    // The secret and its exact destination live in one non-syncing Keychain item.
    private static func item(_ kind: ProviderKind, label: String?) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.jpcc0.PortPilot.inventory.v1",
         kSecAttrAccount as String: kind.rawValue + (label.map { "/" + $0 } ?? ""),
         kSecAttrSynchronizable as String: false]
    }

    // Empty means the original per-provider account from 1.2. Fetch names only
    // on request, without reading passwords or contacting an endpoint.
    static func labels(_ kind: ProviderKind) async throws -> [String] {
        #if TESTING
        LiveAccess.check()
        #endif
        try Task.checkCancellation()
        var query = item(kind, label: nil)
        query[kSecAttrAccount as String] = nil
        query[kSecReturnAttributes as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitAll
        var ref: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &ref)
        if status == errSecItemNotFound { throw ProviderIssue.missing }
        guard status == errSecSuccess, let values = ref as? [[String: Any]] else { throw ProviderIssue.keychain }
        let names = values.compactMap { row -> String? in
            guard let account = row[kSecAttrAccount as String] as? String else { return nil }
            if account == kind.rawValue { return "" }
            let prefix = kind.rawValue + "/"
            guard account.hasPrefix(prefix) else { return nil }
            let label = String(account.dropFirst(prefix.count))
            guard !label.isEmpty, label.count <= 50, label == clean(label) else { return nil }
            return label
        }.sorted()
        guard !names.isEmpty else { throw ProviderIssue.missing }
        return names
    }

    static func save(_ credential: ProviderCredential) async throws {
        #if TESTING
        LiveAccess.check()
        #endif
        let selector = item(credential.profile.kind, label: credential.profile.label)
        try Task.checkCancellation()
        let data = try JSONEncoder().encode(credential)
        var add = selector
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        var status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem {
            status = SecItemUpdate(selector as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        }
        guard status == errSecSuccess else { throw ProviderIssue.keychain }
    }

    static func load(_ kind: ProviderKind, label: String?) async throws -> ProviderCredential {
        #if TESTING
        LiveAccess.check()
        #endif
        try Task.checkCancellation()
        var query = item(kind, label: label)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var ref: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &ref)
        if status == errSecItemNotFound { throw ProviderIssue.missing }
        guard status == errSecSuccess, let data = ref as? Data,
              let value = try? JSONDecoder().decode(ProviderCredential.self, from: data),
              value.profile.kind == kind, value.profile.label == label else { throw ProviderIssue.keychain }
        return value
    }

    static func forget(_ kind: ProviderKind, label: String?) async throws {
        #if TESTING
        LiveAccess.check()
        #endif
        try Task.checkCancellation()
        let status = SecItemDelete(item(kind, label: label) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw ProviderIssue.keychain }
    }
}

typealias ProviderExchange = (URLRequest) async throws -> (HTTPURLResponse, Data)

final class ProviderHTTP: NSObject, URLSessionTaskDelegate {
    static let responseLimit = 2_097_152

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        // Let macOS evaluate server trust. Decline interactive, proxy and stored credentials.
        completionHandler(challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
                          ? .performDefaultHandling : .rejectProtectionSpace, nil)
    }

    static func validate(_ response: HTTPURLResponse, request: URLRequest) throws {
        guard response.url == request.url else { throw ProviderIssue.transport }
        guard response.statusCode == 200 else { throw ProviderIssue.http(response.statusCode) }
        guard let mime = response.mimeType, mime == "application/json" || mime.hasSuffix("+json") else {
            throw ProviderIssue.format
        }
        guard response.expectedContentLength <= responseLimit else { throw ProviderIssue.limit }
    }

    static func ephemeralSession() -> URLSession {
        #if TESTING
        LiveAccess.check()
        #endif
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCredentialStorage = nil
        config.tlsMinimumSupportedProtocolVersion = .TLSv12
        config.timeoutIntervalForResource = 20
        return URLSession(configuration: config, delegate: ProviderHTTP(), delegateQueue: nil)
    }

    static func read(_ request: URLRequest) async throws -> (HTTPURLResponse, Data) {
        let session = ephemeralSession()
        defer { session.invalidateAndCancel() }
        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else { throw ProviderIssue.transport }
        try validate(http, request: request)
        var body = Data()
        for try await byte in bytes {
            guard body.count < responseLimit else { throw ProviderIssue.limit }
            if body.count.isMultiple(of: 4096) { try Task.checkCancellation() }
            body.append(byte)
        }
        return (http, body)
    }
}
