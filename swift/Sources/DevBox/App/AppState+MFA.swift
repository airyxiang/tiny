import Foundation

extension AppState {
    func addMFASecret(issuer: String, secret: String, name: String) throws {
        guard mfaSession.authorized else { throw KeyFailure.denied }
        let issuer = issuer.trimmingCharacters(in: .whitespacesAndNewlines)
        let secret = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        try database.addMFA(name: name.isEmpty ? issuer : name, secret: secret, issuer: issuer, store: mfaSession.store)
        reloadMFA()
    }

    func removeMFASecret(_ secret: MFASecret) {
        guard mfaSession.authorized, mfa.contains(secret) else { return }
        guard (try? database.removeMFA(secret, store: mfaSession.store)) != nil else {
            showToast(UIStrings.text("删除 MFA 失败", "Failed to delete MFA account"))
            return
        }
        mfaSession.lock()
        reloadMFA()
    }

    func copyMFACode(_ account: MFASecret) {
        guard mfa.contains(account), let code = mfaSession.code(for: account) else { return }
        guard monitor.copyCode(code) else {
            showToast(UIStrings.text("2FA 验证码复制失败", "Could not copy 2FA code"))
            return
        }
        showToast(UIStrings.text("2FA 验证码已复制", "2FA code copied"))
    }
}
