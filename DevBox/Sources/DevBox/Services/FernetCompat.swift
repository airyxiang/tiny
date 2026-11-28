import Foundation
import CommonCrypto
import CryptoKit
import Security

/// Fernet (AES-128-CBC + HMAC-SHA256) compatible with Python's `cryptography.fernet`,
/// so a database written by either app can be read by the other.
enum FernetCompat {
    private static let service = "DevBox"
    private static let account = "clipboard-encryption-key"

    private static func base64URLDecode(_ token: String) -> Data? {
        var text = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        return Data(base64Encoded: text)
    }

    static func decrypt(_ token: String) -> String? {
        // Token layout: version(1) | timestamp(8) | iv(16) | ciphertext | hmac(32)
        guard let key = key(), let data = base64URLDecode(token), data.count >= 1 + 8 + 16 + 16 + 32, data[0] == 0x80 else { return nil }
        let signedPart = data.prefix(data.count - 32)
        let signature = data.suffix(32)
        let expected = HMAC<SHA256>.authenticationCode(for: signedPart, using: SymmetricKey(data: key.prefix(16)))
        guard Data(expected) == Data(signature) else { return nil }

        let iv = data.subdata(in: 9..<25)
        let ciphertext = data.subdata(in: 25..<(data.count - 32))
        guard let plain = crypt(CCOperation(kCCDecrypt), key: key.suffix(16), iv: iv, input: ciphertext) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    static func encrypt(_ text: String) -> String? {
        guard let key = key(createIfMissing: true) else { return nil }
        var iv = Data(count: kCCBlockSizeAES128)
        let ivCount = iv.count
        guard iv.withUnsafeMutableBytes({ SecRandomCopyBytes(kSecRandomDefault, ivCount, $0.baseAddress!) }) == errSecSuccess,
              let ciphertext = crypt(CCOperation(kCCEncrypt), key: key.suffix(16), iv: iv, input: Data(text.utf8)) else { return nil }

        var token = Data([0x80])
        var timestamp = UInt64(Date().timeIntervalSince1970).bigEndian
        token.append(Data(bytes: &timestamp, count: 8))
        token.append(iv)
        token.append(ciphertext)
        token.append(Data(HMAC<SHA256>.authenticationCode(for: token, using: SymmetricKey(data: key.prefix(16)))))
        return token.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
    }

    private static func crypt(_ operation: CCOperation, key: Data, iv: Data, input: Data) -> Data? {
        var output = Data(count: input.count + kCCBlockSizeAES128)
        var moved = 0
        let outputCount = output.count
        let status = output.withUnsafeMutableBytes { outPtr in
            key.withUnsafeBytes { keyPtr in
                iv.withUnsafeBytes { ivPtr in
                    input.withUnsafeBytes { inPtr in
                        CCCrypt(operation, CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionPKCS7Padding),
                                keyPtr.baseAddress, key.count, ivPtr.baseAddress,
                                inPtr.baseAddress, input.count, outPtr.baseAddress, outputCount, &moved)
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return output.prefix(moved)
    }

    /// True when a key exists (or can be created), i.e. sensitive content can really be encrypted.
    static var isAvailable: Bool { key(createIfMissing: true) != nil }

    private static let cacheLock = NSLock()
    nonisolated(unsafe) private static var cachedKey: Data?

    /// Fernet keys are URL-safe base64 of 32 bytes (`Fernet.generate_key()`).
    private static func decodeKey(_ encoded: Data) -> Data? {
        guard var text = String(data: encoded, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return nil }
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let key = Data(base64Encoded: text), key.count == 32 else { return nil }
        return key
    }

    private static var fallbackKeyURL: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/DevBox/enc.key")
    }

    private static var keychainQuery: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
    }

    fileprivate static func key(createIfMissing: Bool = false) -> Data? {
        cacheLock.lock(); defer { cacheLock.unlock() }
        if let cachedKey { return cachedKey }
        if let value = ProcessInfo.processInfo.environment["CLIP_PANEL_ENC_KEY"], let key = decodeKey(Data(value.utf8)) {
            cachedKey = key
            return key
        }
        if let data = try? Data(contentsOf: fallbackKeyURL), let key = decodeKey(data) {
            cachedKey = key
            return key
        }
        var query = keychainQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data, let key = decodeKey(data) {
            cachedKey = key
            return key
        }
        guard createIfMissing else { return nil }

        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { return nil }
        let key = Data(bytes)
        let encoded = key.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
        var add = keychainQuery
        add[kSecValueData as String] = Data(encoded.utf8)
        if SecItemAdd(add as CFDictionary, nil) != errSecSuccess {
            let url = fallbackKeyURL
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard (try? Data(encoded.utf8).write(to: url, options: .atomic)) != nil else { return nil }
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        }
        cachedKey = key
        return key
    }
}
