import Foundation

extension AppState {
    func addMFASecret(issuer: String, secret: String, name: String) throws {
        let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try database.addMFA(name: name.isEmpty ? issuer : name, secret: secret, issuer: issuer)
        reloadMFA()
    }

    func removeMFASecret(_ secret: MFASecret) {
        try? database.removeMFA(secret.id)
        reloadMFA()
    }

    /// Copies a one-time code without recording it in history (goes through `copy`, which suppresses capture).
    func copyMFACode(_ code: String) {
        copy(ClipboardItem(id: 0, content: code, contentType: .text, timestamp: Date(), tags: [], pinned: false, encrypted: false, contentHash: nil))
        showToast(UIStrings.text("2FA 验证码已复制", "2FA code copied"))
    }
}
