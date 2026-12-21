import SwiftUI

struct SettingsDialog: View {
    @EnvironmentObject var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var draft = SettingsDraft(AppSettings())
    @State private var keywordsText = ""
    @State private var showKeywords = false
    @State private var errorMessage: String?
    @State private var showKeyBackup = false
    @State private var loaded = false

    private var keywordCount: Int { SettingsDraft.keywords(fromText: keywordsText).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Grid(alignment: .topLeading, horizontalSpacing: 10, verticalSpacing: 10) {
                row(UIStrings.text("关于", "About")) {
                    Button(BuildInfo.current.label) { BuildInfo.current.showAbout() }
                        .buttonStyle(.plain).font(.caption).foregroundStyle(Theme.textPrimary)
                }
                row("唤起快捷键:") {
                    TextField("例如：ctrl+alt+cmd+i", text: $draft.hotkey).textFieldStyle(PanelFieldStyle())
                }
                row("最大记录数:") {
                    HStack(spacing: 6) {
                        TextField("", value: $draft.maxItems, format: .number.grouping(.never))
                            .textFieldStyle(PanelFieldStyle()).frame(width: 90)
                        Stepper("", value: $draft.maxItems, in: 10...1000, step: 10).labelsHidden()
                        Spacer(minLength: 0)
                    }
                }
                row("敏感词:") {
                    HStack {
                        Text(keywordCount == 0 ? "未配置" : "已配置 \(keywordCount) 个").foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Button(showKeywords ? "收起" : "编辑") { showKeywords.toggle() }
                            .buttonStyle(PanelButtonStyle(checked: showKeywords))
                            .padding(.horizontal, 12).padding(.vertical, 4)
                    }
                }
                if showKeywords {
                    row("") {
                        TextEditor(text: $keywordsText)
                            .font(.system(size: 12, design: .monospaced))
                            .scrollContentBackground(.hidden)
                            .foregroundStyle(Theme.textPrimary)
                            .padding(4)
                            .frame(height: 96)
                            .background(Theme.inputFill, in: RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: Theme.radiusMD, style: .continuous).stroke(Theme.borderStrong, lineWidth: 1))
                            .overlay(alignment: .topLeading) {
                                if keywordsText.isEmpty {
                                    Text("每行一个关键词（不区分大小写）").font(.system(size: 12)).foregroundStyle(Theme.textMuted).padding(9).allowsHitTesting(false)
                                }
                            }
                    }
                }
                row("") { check("命中后从候选区隐藏", $draft.sensitivePanelHidden) }
                row("") { check("命中后显示悬浮提醒", $draft.sensitiveIndicatorEnabled) }
                row("悬浮位置:") {
                    Picker("", selection: $draft.sensitiveIndicatorCorner) {
                        ForEach(SensitiveCorner.all, id: \.value) { Text($0.title).tag($0.value) }
                    }
                    .labelsHidden().pickerStyle(.menu).frame(maxWidth: 140, alignment: .leading)
                }
                row(UIStrings.text("安全", "Security")) {
                    Button(UIStrings.text("数据库密钥与备份…", "Database key and backup…")) { showKeyBackup = true }
                        .buttonStyle(PanelButtonStyle()).padding(.horizontal, 12).padding(.vertical, 4)
                }
                row("辅助操作:") { check("按 Shift+Enter 以纯文本（无格式）复制", $draft.shiftEnterPlain) }
                row("启用模块:") { check("计算器 / 转换工具", $draft.calculatorEnabled) }
                row("") { check("MFA 验证码", $draft.mfaEnabled) }
                row("") { check("收藏夹", $draft.favoritesEnabled) }
                row("窗口透明度:") {
                    HStack(spacing: 8) {
                        Slider(value: Binding(get: { Double(draft.windowOpacity) }, set: { draft.windowOpacity = Int($0.rounded()) }), in: 20...100, step: 1)
                        Text("\(draft.windowOpacity)%").frame(width: 42, alignment: .trailing)
                    }
                }
                row(UIStrings.text("布局:", "Layout:")) {
                    Button(UIStrings.text("恢复默认布局", "Restore default layout")) {
                        let defaults = AppSettings()
                        draft.historyWidthRatio = defaults.historyWidthRatio
                        draft.calculatorHeightRatio = defaults.calculatorHeightRatio
                        draft.editorWidthRatio = defaults.editorWidthRatio
                        draft.languageToolsWidthRatio = defaults.languageToolsWidthRatio
                    }
                    .buttonStyle(PanelButtonStyle())
                }
                row("界面语言:") {
                    Picker("", selection: $draft.language) {
                        ForEach(AppLanguage.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.menu).frame(maxWidth: 140, alignment: .leading)
                }
                row(UIStrings.text("外观模式", "Appearance")) {
                    Picker(UIStrings.text("外观模式", "Appearance"), selection: $draft.appearance) {
                        ForEach(AppAppearance.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                    .labelsHidden().pickerStyle(.segmented)
                }
            }
            HStack {
                Spacer()
                Button(UIStrings.text("取消", "Cancel")) { dismiss() }
                    .buttonStyle(PanelButtonStyle()).padding(.horizontal, 16).padding(.vertical, 6)
                    .keyboardShortcut(.cancelAction)
                Button(UIStrings.text("确定", "Save")) { save() }
                    .buttonStyle(PanelButtonStyle(prominent: true)).padding(.horizontal, 16).padding(.vertical, 6)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 380)
        .background(SideStyle.dialogBackground)
        .background(DialogReturnKey(submit: save))
        .onAppear(perform: load)
        .sheet(isPresented: $showKeyBackup) { KeyBackupDialog().environmentObject(state) }
        .alert("错误", isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } })) {
            Button(UIStrings.text("好", "OK")) {}
        } message: { Text(errorMessage ?? "") }
    }

    private func row<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.ink).gridColumnAlignment(.trailing)
            content().frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func check(_ title: String, _ binding: Binding<Bool>) -> some View {
        Toggle(isOn: binding) { Text(title).foregroundStyle(Theme.ink) }.toggleStyle(.checkbox)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        draft = SettingsDraft(state.settings)
        draft.sensitiveIndicatorCorner = SensitiveCorner.normalized(draft.sensitiveIndicatorCorner)
        keywordsText = draft.sensitiveKeywords.joined(separator: "\n")
    }

    private func save() {
        guard !draft.hotkey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            errorMessage = "快捷键不能为空"
            return
        }
        var result = draft
        result.maxItems = min(1000, max(10, draft.maxItems))
        result.sensitiveKeywords = SettingsDraft.keywords(fromText: keywordsText)
        let changed = result != SettingsDraft(state.settings)
        state.applySettingsDraft(result)
        if changed { state.showToast("设置已保存") }
        dismiss()
    }
}
