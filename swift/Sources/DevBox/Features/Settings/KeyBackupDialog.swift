import AppKit
import LocalAuthentication
import SwiftUI

struct KeyBackupDialog: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var restoring = false
    @State private var password = ""
    @State private var confirmation = ""
    @State private var status = ""
    @State private var message = ""
    @State private var busy = false
    @State private var includeMFA = false

    private func label(_ zh: String, _ en: String) -> String { UIStrings.text(zh, en) }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(label("数据库密钥", "Database key")).font(.headline)
            Text(status).fixedSize(horizontal: false, vertical: true)
            Picker("", selection: $restoring) {
                Text(label("备份密钥", "Back up key")).tag(false)
                Text(label("恢复密钥", "Restore key")).tag(true)
            }.labelsHidden().pickerStyle(.segmented)
            if !restoring {
                Toggle(label("包含 MFA 密钥", "Include MFA secrets"), isOn: $includeMFA)
            }
            Text(label("请另行备份加密的 tiny.db。换机恢复 MFA 需要包含 MFA 密钥的备份，请在账户变更后更新备份。",
                       "Back up tiny.db separately. To restore MFA on another Mac, include MFA secrets and refresh the backup after account changes."))
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SecureField(label("备份密码（至少 12 个字符）", "Backup password (12+ characters)"), text: $password)
            if !restoring {
                SecureField(label("确认备份密码", "Confirm backup password"), text: $confirmation)
            }
            if !message.isEmpty { Text(message).fixedSize(horizontal: false, vertical: true) }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Spacer()
                Button(label("关闭", "Close")) { dismiss() }.keyboardShortcut(.cancelAction)
                Button(restoring ? label("选择备份并恢复…", "Choose backup and restore…") : label("保存新备份…", "Save new backup…")) {
                    chooseFile()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(password.isEmpty || (!restoring && (password != confirmation || password.trimmingCharacters(in: .whitespacesAndNewlines).count < 12)))
            }
        }
        .padding(20).frame(width: 420)
        .disabled(busy).interactiveDismissDisabled(busy)
        .onChange(of: restoring) { _, _ in password = ""; confirmation = ""; message = "" }
        .task { await refresh() }
    }

    private func refresh() async {
        busy = true
        defer { busy = false }
        let db = state.database
        do {
            try await Task.detached { _ = try db.verifiedDatabaseKey() }.value
            status = label("SQLCipher 整库加密 · 钥匙串密钥已验证", "SQLCipher database encryption · Keychain key verified")
        } catch { status = describe(error); return }
    }

    private func chooseFile() {
        let panel: NSSavePanel
        if restoring {
            let open = NSOpenPanel()
            open.canChooseDirectories = false
            open.allowsMultipleSelection = false
            panel = open
        } else {
            panel = NSSavePanel()
            panel.nameFieldStringValue = "Tiny-\(Int(Date().timeIntervalSince1970)).tinykey"
        }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        busy = true
        message = ""
        let db = state.database
        let secret = password
        let restore = restoring
        let withMFA = includeMFA
        password = ""
        confirmation = ""
        Task {
            defer { busy = false }
            let reason = restore ? label("恢复 Tiny 数据库密钥", "Restore the Tiny database key") : label("备份 Tiny 数据库密钥及所选凭证", "Back up the Tiny database key and selected credentials")
            guard (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) == true else {
                message = label("未通过系统身份验证，操作已取消。", "Authentication was not completed. Operation cancelled.")
                return
            }
            do {
                try await Task.detached {
                    if restore { try db.restoreClipboardKey(password: secret, from: url) }
                    else { try db.exportClipboardKey(password: secret, to: url, includeMFA: withMFA) }
                }.value
                if restore { state.mfaSession.lock(); state.reload() }
                message = restore ? label("密钥已恢复并校验。", "Key restored and verified.") : label("已保存加密备份。", "Encrypted backup saved.")
            } catch { message = describe(error) }
            await refresh()
        }
    }

    private func describe(_ error: Error) -> String {
        switch error as? KeyFailure {
        case .locked: return label("钥匙串已锁定或不允许交互，请解锁后重试。", "Keychain locked or interaction blocked. Unlock and retry.")
        case .denied: return label("钥匙串访问被拒绝或取消。", "Keychain access denied or cancelled.")
        case .missing: return label("缺少解密密钥，请恢复原备份。", "Decryption key missing. Restore the original backup.")
        case .conflict: return label("检测到不同密钥，未覆盖。", "A different key already exists. It was not replaced.")
        case .mismatch: return label("密钥、MFA 账户列表与备份不匹配，或记录已损坏。", "Key mismatch or damaged encrypted records.")
        case .invalidBackup: return label("密码错误或备份文件无效。", "Wrong password or invalid backup.")
        case .password: return label("请使用至少 12 个字符、最多 1024 字节的密码。", "Use at least 12 characters and at most 1024 bytes.")
        case .unavailable: return label("密钥无效或钥匙串不可用。", "Invalid key or Keychain unavailable.")
        default: return label("操作失败，请检查数据库、文件权限并使用新文件名。", "Check the database, file permissions and use a new file name.")
        }
    }
}
