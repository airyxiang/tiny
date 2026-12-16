import SwiftUI

enum SideStyle {
    static let dialogBackground = Color(white: 0.24)
    static let selectorFill = Color.white.opacity(0.10)
    static let selectorFillHover = Color.white.opacity(0.15)
    static func progressColor(remaining: Int) -> Color {
        if remaining <= 5 { return Theme.danger }
        if remaining <= 10 { return Theme.warning }
        return Theme.accent
    }
}

struct MFASection: View {
    @EnvironmentObject var state: AppState
    @State private var selectedID: Int64?
    @State private var showAdd = false
    @State private var flashOn = false
    @State private var flashTask: Task<Void, Never>?
    @State private var pendingDelete: MFASecret?
    @State private var selectorHover = false

    private var current: MFASecret? { state.mfa.first { $0.id == selectedID } ?? state.mfa.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                SectionHeading(title: "2FA (\(state.mfa.count))", icon: "checkmark.shield.fill", tint: Theme.mint)
                Spacer()
                PanelAction(icon: "plus", title: UIStrings.text("添加 2FA", "Add 2FA")) { showAdd = true }
            }
            VStack(spacing: 8) {
                if let current {
                    if state.windowVisible { row(for: current) }
                } else {
                    Text(UIStrings.text("暂无 2FA 条目", "No 2FA entries"))
                        .foregroundStyle(Theme.textSecondary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(10)
            .background(flashOn ? Theme.success.opacity(0.24) : Theme.result, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(flashOn ? Theme.success : Theme.border))
        }
        .sheet(isPresented: $showAdd) { MFAAddDialog().environmentObject(state) }
        .alert("删除 2FA", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }), presenting: pendingDelete) { secret in
            Button(UIStrings.text("删除", "Delete"), role: .destructive) { state.removeMFASecret(secret) }
            Button(UIStrings.text("取消", "Cancel"), role: .cancel) {}
        } message: { secret in
            Text("确定删除「\(secret.name)」吗？")
        }
    }

    private func row(for secret: MFASecret) -> some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let code = TOTP.code(secret: secret.secret, date: context.date) ?? "------"
            let remaining = 30 - Int(context.date.timeIntervalSince1970) % 30
            let color = SideStyle.progressColor(remaining: remaining)
            VStack(spacing: 7) {
                HStack(spacing: 6) {
                    selector(current: secret).help(secret.name)
                    Button { copy(code) } label: {
                        HStack(spacing: 7) {
                            Text("\(code.prefix(3)) \(code.suffix(3))")
                                .font(.system(size: 22, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Theme.mint)
                            Image(systemName: flashOn ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 13)).foregroundStyle(flashOn ? Theme.success : Theme.textSecondary)
                        }
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(UIStrings.text("单击复制验证码", "Click to copy code"))
                }
                HStack(spacing: 8) {
                    GeometryReader { proxy in
                        Capsule().fill(Theme.control)
                            .overlay(alignment: .leading) {
                                Capsule().fill(color).frame(width: proxy.size.width * CGFloat(remaining) / 30)
                            }
                    }
                    .frame(height: 4)
                    Text("\(remaining)s").font(Theme.mono).foregroundStyle(color).frame(width: 28)
                }
            }
            .contextMenu {
                Button(UIStrings.text("复制验证码", "Copy code")) { copy(code) }
                Button(UIStrings.text("删除", "Delete"), role: .destructive) { pendingDelete = secret }
            }
        }
    }

    private func selector(current secret: MFASecret) -> some View {
        Menu {
            ForEach(state.mfa) { item in
                Button { selectedID = item.id } label: {
                    if item.id == secret.id { Label(item.name, systemImage: "checkmark") } else { Text(item.name) }
                }
            }
        } label: {
            HStack {
                Text(secret.name).lineLimit(1).foregroundStyle(Theme.textPrimary)
                Spacer(minLength: 4)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(selectorHover ? SideStyle.selectorFillHover : SideStyle.selectorFill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(Theme.borderStrong, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
        .onHover { selectorHover = $0 }
        .help(UIStrings.text("选择 2FA 条目", "Select 2FA entry"))
    }

    private func copy(_ code: String) {
        guard code != "------" else { return }
        state.copyMFACode(code)
        flashTask?.cancel()
        flashOn = true
        flashTask = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(200))
            if !Task.isCancelled { flashOn = false }
        }
    }
}

struct MFAAddDialog: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var issuer = ""
    @State private var secret = ""
    @State private var name = ""
    @State private var errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(UIStrings.text("添加MFA", "Add MFA")).font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
            field("Issuer:") { TextField("", text: $issuer) }
            field("Secret:") { TextField("Secret", text: $secret) }
            field("Name:") { TextField("名称", text: $name) }
            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(PanelButtonStyle()).padding(.horizontal, 14).padding(.vertical, 6)
                    .keyboardShortcut(.cancelAction)
                Button("确定") { submit() }
                    .buttonStyle(PanelButtonStyle(fill: Theme.accent)).padding(.horizontal, 14).padding(.vertical, 6)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .textFieldStyle(PanelFieldStyle())
        .padding(18)
        .frame(width: 340)
        .background(SideStyle.dialogBackground)
        .preferredColorScheme(.dark)
        .alert("错误", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button("好") {}
        } message: { Text(errorMessage ?? "") }
    }

    private func field<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            Text(label).foregroundStyle(.white).frame(width: 56, alignment: .trailing)
            content()
        }
    }

    private func submit() {
        guard !issuer.trimmingCharacters(in: .whitespaces).isEmpty, !secret.trimmingCharacters(in: .whitespaces).isEmpty else {
            errorMessage = "请输入正确的值"
            return
        }
        do {
            try state.addMFASecret(issuer: issuer, secret: secret, name: name)
            state.showToast("已成功添加 MFA 验证码")
            dismiss()
        } catch {
            errorMessage = "添加 MFA 验证码失败：\(error.localizedDescription)"
        }
    }
}
