import SwiftUI

enum SideStyle {
    static let dialogBackground = Color(white: 0.24)
    static let rowFill = Color.white.opacity(0.08)
    static let selectorFill = Color.white.opacity(0.10)
    static let selectorFillHover = Color.white.opacity(0.15)
    static let flashFill = Theme.accent.opacity(0.58)
    static let flashBorder = Color(red: 120 / 255, green: 200 / 255, blue: 1).opacity(0.95)

    static func progressColor(remaining: Int) -> Color {
        if remaining <= 7 { return Color(red: 1, green: 69 / 255, blue: 58 / 255).opacity(0.95) }
        if remaining <= 15 { return Color(red: 1, green: 159 / 255, blue: 10 / 255).opacity(0.95) }
        return Color(red: 52 / 255, green: 199 / 255, blue: 89 / 255).opacity(0.95)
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
                Text("2FA (\(state.mfa.count))").font(.system(size: 13)).foregroundStyle(.white)
                Spacer()
                Button { showAdd = true } label: {
                    Text("+").font(.system(size: 14)).frame(width: 20, height: 20).contentShape(Rectangle())
                }
                .buttonStyle(PanelButtonStyle(fill: .clear, radius: 3))
                .help(UIStrings.text("添加 2FA", "Add 2FA"))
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
                if state.windowVisible { progressBar }
            }
            .padding(8)
            .surface()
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
            HStack(spacing: 8) {
                selector(current: secret)
                codeField(code)
            }
            .padding(8)
            .background(SideStyle.rowFill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(Theme.border, lineWidth: 1))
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

    private func codeField(_ code: String) -> some View {
        Text(code)
            .font(.system(size: 13, design: .monospaced))
            .foregroundStyle(flashOn ? Color.white : Theme.monoGreen)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .frame(width: 120)
            .background(flashOn ? SideStyle.flashFill : Theme.inputFill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(flashOn ? SideStyle.flashBorder : Theme.borderStrong, lineWidth: 1))
            .contentShape(Rectangle())
            .onTapGesture { copy(code) }
            .onHover { $0 ? NSCursor.pointingHand.push() : NSCursor.pop() }
            .help(UIStrings.text("单击复制验证码", "Click to copy code"))
    }

    private var progressBar: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = 30 - Int(context.date.timeIntervalSince1970) % 30
            GeometryReader { proxy in
                ZStack {
                    RoundedRectangle(cornerRadius: 4, style: .continuous).fill(Color.white.opacity(0.10))
                    HStack(spacing: 0) {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(SideStyle.progressColor(remaining: remaining))
                            .frame(width: proxy.size.width * CGFloat(remaining) / 30)
                        Spacer(minLength: 0)
                    }
                    Text(UIStrings.text("剩余 \(remaining)s", "\(remaining)s left")).font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.86))
                }
            }
            .frame(height: 16)
            .animation(.linear(duration: 0.25), value: remaining)
        }
    }

    private func copy(_ code: String) {
        guard code != "------" else { return }
        state.copyMFACode(code)
        flashTask?.cancel()
        flashTask = Task { @MainActor in
            for phase in 0..<4 {
                flashOn = phase % 2 == 0
                try? await Task.sleep(for: .milliseconds(90))
                if Task.isCancelled { return }
            }
            flashOn = false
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
