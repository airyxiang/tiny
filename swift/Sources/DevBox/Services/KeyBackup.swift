import CommonCrypto
import CryptoKit
import Foundation
import Security

enum KeyFailure: Error, Equatable {
    case locked, denied, unavailable, missing, mismatch, conflict, invalidBackup, password, file
}

/// v2: fixed header, 16-byte salt, AES-GCM combined nonce, 32-byte key and tag.
/// The format fixes the work factor so untrusted input cannot increase it.
enum KeyBackup {
    private static let header = Data("TinyKey\u{2}".utf8)
    // v3 authenticates a database key and the selected database's MFA references together.
    private static let bundleHeader = Data("TinyKey\u{3}".utf8)
    private static let maximumSize = 4 * 1024 * 1024
    struct Contents: Codable, Equatable {
        let key: Data
        let seeds: [String: String]?
    }

    private static let saltLength = 16
    private static let size = header.count + saltLength + 12 + 32 + 16

    private static func derive(_ password: String, salt: Data) throws -> SymmetricKey {
        let bytes = Array(password.precomposedStringWithCanonicalMapping.utf8)
        guard !bytes.isEmpty, bytes.count <= 1024 else { throw KeyFailure.password }
        var output = [UInt8](repeating: 0, count: 32)
        let status = bytes.withUnsafeBytes { secret in
            salt.withUnsafeBytes { random in
                CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2),
                    secret.bindMemory(to: Int8.self).baseAddress, secret.count,
                    random.bindMemory(to: UInt8.self).baseAddress, random.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 600_000, &output, 32)
            }
        }
        guard status == kCCSuccess else { throw KeyFailure.unavailable }
        return SymmetricKey(data: output)
    }

    static func validatePassword(_ password: String) throws {
        guard password.trimmingCharacters(in: .whitespacesAndNewlines).count >= 12,
              password.precomposedStringWithCanonicalMapping.utf8.count <= 1024 else { throw KeyFailure.password }
    }

    static func seal(_ key: Data, password: String, seeds: [String: String]? = nil) throws -> Data {
        guard key.count == 32 else { throw KeyFailure.unavailable }
        try validatePassword(password)
        var bytes = [UInt8](repeating: 0, count: saltLength)
        guard SecRandomCopyBytes(kSecRandomDefault, saltLength, &bytes) == errSecSuccess else { throw KeyFailure.unavailable }
        let salt = Data(bytes)
        let prefix = (seeds == nil ? header : bundleHeader) + salt
        let payload = seeds == nil ? key : try JSONEncoder().encode(Contents(key: key, seeds: seeds))
        guard payload.count + prefix.count + 28 <= maximumSize else { throw KeyFailure.file }
        let box = try AES.GCM.seal(payload, using: derive(password, salt: salt), authenticating: prefix)
        guard let combined = box.combined else { throw KeyFailure.unavailable }
        return prefix + combined
    }

    static func open(_ data: Data, password: String) throws -> Data {
        try decode(data, password: password).key
    }

    static func decode(_ data: Data, password: String) throws -> Contents {
        let bundle = data.starts(with: bundleHeader)
        guard (bundle && data.count > size && data.count <= maximumSize) ||
              (data.count == size && data.starts(with: header)) else { throw KeyFailure.invalidBackup }
        let prefix = data.prefix(header.count + saltLength)
        let secret = try derive(password, salt: prefix.suffix(saltLength))
        guard let box = try? AES.GCM.SealedBox(combined: data.dropFirst(prefix.count)),
              let payload = try? AES.GCM.open(box, using: secret, authenticating: prefix) else {
            throw KeyFailure.invalidBackup
        }
        if !bundle { return Contents(key: payload, seeds: nil) }
        guard let contents = try? JSONDecoder().decode(Contents.self, from: payload),
              contents.key.count == 32, contents.seeds != nil else { throw KeyFailure.invalidBackup }
        return contents
    }

    static func read(_ url: URL, password: String) throws -> Contents {
        guard url.isFileURL, (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let file = try? FileHandle(forReadingFrom: url) else { throw KeyFailure.file }
        defer { try? file.close() }
        guard let data = try file.read(upToCount: maximumSize + 1) else { throw KeyFailure.invalidBackup }
        return try decode(data, password: password)
    }
}
