import Foundation
import CommonCrypto
import CryptoKit
import Security

/// Existing encrypted clipboard records use Fernet tokens.
enum FernetCompat {
    private static func base64URLDecode(_ token: String) -> Data? {
        var text = token.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while text.count % 4 != 0 { text += "=" }
        return Data(base64Encoded: text)
    }

    static func decrypt(_ token: String, key: Data) -> String? {
        // Token layout: version(1) | timestamp(8) | iv(16) | ciphertext | hmac(32)
        guard key.count == 32, let data = base64URLDecode(token), data.count >= 1 + 8 + 16 + 16 + 32, data[0] == 0x80 else { return nil }
        let signedPart = data.prefix(data.count - 32)
        let signature = data.suffix(32)
        let expected = HMAC<SHA256>.authenticationCode(for: signedPart, using: SymmetricKey(data: key.prefix(16)))
        guard Data(expected) == Data(signature) else { return nil }

        let iv = data.subdata(in: 9..<25)
        let ciphertext = data.subdata(in: 25..<(data.count - 32))
        guard let plain = crypt(CCOperation(kCCDecrypt), key: key.suffix(16), iv: iv, input: ciphertext) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    static func encrypt(_ text: String, key: Data) -> String? {
        guard key.count == 32 else { return nil }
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
}
