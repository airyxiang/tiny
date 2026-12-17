import Foundation
import Security

/// The file-based login Keychain keeps each seed local and separate from the database key.
struct MFAKeyStore {
    let read: (String) throws -> String?
    let add: (String, String) throws -> Void
    let remove: (String) throws -> Void

    private static func query(_ id: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "com.airyxiang.tiny.mfa",
         kSecAttrAccount as String: id]
    }

    private static func requireSuccess(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecDuplicateItem: throw KeyFailure.conflict
        case errSecUserCanceled, errSecAuthFailed: throw KeyFailure.denied
        case errSecInteractionNotAllowed: throw KeyFailure.locked
        default: throw KeyFailure.unavailable
        }
    }

    static let local = MFAKeyStore(read: { id in
        var request = query(id)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        try requireSuccess(status)
        guard let bytes = value as? Data, let seed = String(data: bytes, encoding: .utf8) else {
            throw KeyFailure.unavailable
        }
        return seed
    }, add: { id, seed in
        var request = query(id)
        request[kSecValueData as String] = Data(seed.utf8)
        try requireSuccess(SecItemAdd(request as CFDictionary, nil))
    }, remove: { id in
        let status = SecItemDelete(query(id) as CFDictionary)
        if status != errSecItemNotFound { try requireSuccess(status) }
    })

    func install(_ seed: String, for id: String, preserveLegacy: Bool = false) throws {
        let now = Date()
        let code = TOTP.code(secret: seed, date: now)
        guard UUID(uuidString: id) != nil, !seed.isEmpty, code != nil || preserveLegacy else {
            throw KeyFailure.invalidBackup
        }
        if let existing = try read(id) {
            guard existing.utf8.elementsEqual(seed.utf8) else { throw KeyFailure.conflict }
        } else {
            try add(id, seed)
        }
        guard let saved = try read(id), saved.utf8.elementsEqual(seed.utf8),
              TOTP.code(secret: saved, date: now) == code else { throw KeyFailure.mismatch }
    }
}
