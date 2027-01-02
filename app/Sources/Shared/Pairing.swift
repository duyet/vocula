import CryptoKit
import Foundation
import Security

/// What the Mac's pairing link carries: where it is, the token, and which certificate to trust.
struct Pairing: Codable, Equatable {
    let host: String
    let port: Int
    let token: String
    let cert: String

    /// Only a `.local` name is accepted, so a link can never send recordings to the internet.
    /// Simulator builds also accept loopback, for the device test; no device or store build does.
    init?(link: String) {
        guard let parts = URLComponents(string: link.trimmingCharacters(in: .whitespacesAndNewlines)),
              parts.scheme == "vocula", parts.host == "pair" else { return nil }
        let values = Dictionary(
            (parts.queryItems ?? []).map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { first, _ in first })
        guard let host = values["host"], Self.allowed(host),
              let port = values["port"].flatMap(Int.init), (1...65535).contains(port),
              let token = values["token"], Self.matches(token, #"^[A-Za-z0-9_-]{20,}$"#),
              let cert = values["cert"], Self.matches(cert, #"^[0-9a-f]{64}$"#)
        else { return nil }
        (self.host, self.port, self.token, self.cert) = (host, port, token, cert)
    }

    private static func allowed(_ host: String) -> Bool {
        #if targetEnvironment(simulator)
        if host == "127.0.0.1" { return true }
        #endif
        return matches(host, #"^[A-Za-z0-9-]+\.local$"#)
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    // The token is a password for your voices, so it lives in the Keychain.
    private static let item: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "net.duyet.vocula.pairing",
    ]

    static var saved: Pairing? {
        var found: CFTypeRef?
        let query = item.merging([kSecReturnData as String: true]) { _, new in new }
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data
        else { return nil }
        return try? JSONDecoder().decode(Pairing.self, from: data)
    }

    static func save(_ pairing: Pairing?) {
        SecItemDelete(item as CFDictionary)
        guard let pairing, let data = try? JSONEncoder().encode(pairing) else { return }
        let added = item.merging([
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]) { _, new in new }
        SecItemAdd(added as CFDictionary, nil)
    }
}

/// Trusts exactly the certificate named in the pairing link, which the Mac signed itself.
final class PinnedCertificate: NSObject, URLSessionDelegate {
    private let fingerprint: String

    init(_ fingerprint: String) { self.fingerprint = fingerprint }

    func urlSession(
        _ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust, accepts(trust)
        else { return completionHandler(.cancelAuthenticationChallenge, nil) }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    /// Whether the server's own certificate is the one in the link. The deprecated call is on purpose: its
    /// replacement, SecTrustCopyCertificateChain, first has the system judge the certificate. That says
    /// nothing about one the Mac signed itself, and can take longer than the Mac waits for a connection.
    func accepts(_ trust: SecTrust) -> Bool {
        guard let leaf = SecTrustGetCertificateAtIndex(trust, 0) else { return false }
        return SHA256.hash(data: SecCertificateCopyData(leaf) as Data)
            .map { String(format: "%02x", $0) }.joined() == fingerprint
    }
}
