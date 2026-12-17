import Foundation
import LocalAuthentication

@MainActor
final class MFASession: ObservableObject {
    @Published private(set) var unlocked = false
    @Published private(set) var authenticating = false
    let store: MFAKeyStore
    private let lifetime: Duration
    private let authenticate: () async -> Bool
    private var deadline: ContinuousClock.Instant?
    private var expiry: Task<Void, Never>?
    private var revision = 0
    private var cached: (id: String, slot: Int, code: String)?
    var onLock: () -> Void = {}

    init(store: MFAKeyStore = .local, lifetime: Duration = .seconds(300),
         authenticate: @escaping () async -> Bool = {
             let context = LAContext()
             let reason = UIStrings.text("解锁 Tiny 的 MFA 验证码（5 分钟）", "Unlock Tiny MFA codes for five minutes")
             return (try? await context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true
         }) {
        self.store = store
        self.lifetime = lifetime
        self.authenticate = authenticate
    }

    var authorized: Bool {
        guard unlocked, let deadline else { return false }
        return ContinuousClock.now < deadline
    }

    func unlock() async {
        guard !authenticating, !authorized else { return }
        let request = revision
        authenticating = true
        defer { authenticating = false }
        guard await authenticate(), revision == request else { return }
        deadline = ContinuousClock.now.advanced(by: lifetime)
        unlocked = true
        expiry?.cancel()
        expiry = Task { [weak self, lifetime] in
            try? await Task.sleep(for: lifetime)
            guard !Task.isCancelled else { return }
            self?.lock()
        }
    }

    func lock() {
        revision += 1
        expiry?.cancel()
        deadline = nil
        cached = nil
        unlocked = false
        onLock()
    }

    func code(for account: MFASecret, at date: Date = Date()) -> String? {
        guard authorized else { return nil }
        let slot = Int(date.timeIntervalSince1970 / 30)
        if let cached, cached.id == account.keychainID, cached.slot == slot { return cached.code }
        guard let seed = try? store.read(account.keychainID),
              let code = TOTP.code(secret: seed, date: date), authorized else { return nil }
        cached = (account.keychainID, slot, code)
        return code
    }
}
