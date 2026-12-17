import Foundation
import Security

struct ClipboardKeyStore {
    enum Lookup {
        case found(Data), legacy(Data), missing, locked, denied, unavailable

        func value() throws -> Data? {
            switch self {
            case .found(let key), .legacy(let key):
                guard key.count == 32 else { throw KeyFailure.unavailable }
                return key
            case .missing: return nil
            case .locked: throw KeyFailure.locked
            case .denied: throw KeyFailure.denied
            case .unavailable: throw KeyFailure.unavailable
            }
        }
    }

    let lookup: () -> Lookup
    let add: (Data) throws -> Bool

    func existingKey() -> Data? { try? lookup().value() }

    func install(_ key: Data) throws {
        guard key.count == 32, try add(key) else { throw KeyFailure.unavailable }
        let saved = lookup()
        guard case .found = saved, try saved.value() == key else { throw KeyFailure.unavailable }
    }

    static let database = ClipboardKeyStore(
        lookup: { read(legacy: false, database: true) }, add: addSystemKey
    )

    private static func decodeLegacy(_ encoded: Data) -> Lookup {
        guard var text = String(data: encoded, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else { return .unavailable }
        text = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        guard let key = Data(base64Encoded: text), key.count == 32 else { return .unavailable }
        return .legacy(key)
    }

    private static func query(legacy: Bool, database: Bool = false) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: legacy ? "DevBox" : "com.airyxiang.tiny",
         kSecAttrAccount as String: database ? "database-key-v1" : (legacy ? "clipboard-encryption-key" : "clipboard-key-v1")]
    }

    static func result(status: OSStatus, data: Data?, legacy: Bool = false) -> Lookup {
        switch status {
        case errSecItemNotFound: return .missing
        case errSecInteractionNotAllowed: return .locked
        case errSecAuthFailed, errSecUserCanceled: return .denied
        case errSecSuccess:
            guard let data else { return .unavailable }
            if legacy { return decodeLegacy(data) }
            return data.count == 32 ? .found(data) : .unavailable
        default: return .unavailable
        }
    }

    private static func read(legacy: Bool, database: Bool = false) -> Lookup {
        var request = query(legacy: legacy, database: database)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var value: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &value)
        return result(status: status, data: value as? Data, legacy: legacy)
    }

    static func legacyClipboardKey() -> Lookup {
        let primary = read(legacy: false)
        guard case .missing = primary else { return primary }
        if let value = ProcessInfo.processInfo.environment["CLIP_PANEL_ENC_KEY"] {
            return decodeLegacy(Data(value.utf8))
        }
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DevBox/enc.key")
        do {
            return decodeLegacy(try Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            return read(legacy: true)
        } catch {
            return .unavailable
        }
    }

    private static func addSystemKey(_ key: Data) throws -> Bool {
        var add = query(legacy: false, database: true)
        add[kSecValueData as String] = key
        let status = SecItemAdd(add as CFDictionary, nil)
        if status == errSecDuplicateItem { throw KeyFailure.conflict }
        guard status != errSecSuccess else { return true }
        _ = try result(status: status, data: nil).value()
        throw KeyFailure.unavailable
    }
}
