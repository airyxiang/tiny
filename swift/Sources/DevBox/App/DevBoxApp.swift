import AppKit
import ApplicationServices
import LocalAuthentication
import SwiftUI

extension Notification.Name {
    static let devBoxHotkeyChanged = Notification.Name("DevBoxHotkeyChanged")
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) var state: AppState!
    private let hotkey = HotKeyManager()
    private var statusItem: NSStatusItem?
    private var hotkeyObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        buildMainMenu()
        startWithDatabase()
    }

    private func startWithDatabase() {
        let database: Database
        do {
            database = try Database()
            try database.migrateMFA()
            try database.maintainOCR()
        } catch KeyFailure.missing where FileManager.default.fileExists(atPath: Database.defaultPath.path) {
            Task { await recoverDatabase() }
            return
        } catch {
            NSApp.presentError(error)
            NSApp.terminate(nil)
            return
        }
        state = AppState(database: database)
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(lockMFA), name: name, object: nil)
        }
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(lockMFA),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        WindowController.shared.install(state: state)
        buildStatusItem()
        registerHotkey()
        observeHotkeyChanges()
        showOnboardingIfNeeded()
        WindowController.shared.show()
    }

    private func recoverDatabase() async {
        let alert = NSAlert()
        alert.messageText = "Tiny 数据库密钥缺失"
        alert.informativeText = "请输入数据库密钥备份的密码，选择 .tinykey 文件并验证身份。原数据库不会被覆盖。"
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        let restoreSeeds = NSButton(checkboxWithTitle: "同时恢复备份中的 MFA 密钥（账户列表需匹配）", target: nil, action: nil)
        restoreSeeds.state = .on
        let options = NSStackView(views: [field, restoreSeeds])
        options.orientation = .vertical
        options.alignment = .leading
        options.frame = NSRect(x: 0, y: 0, width: 360, height: 60)
        field.widthAnchor.constraint(equalToConstant: 340).isActive = true
        alert.accessoryView = options
        alert.addButton(withTitle: "选择备份")
        alert.addButton(withTitle: "退出")
        let panel = NSOpenPanel()
        guard alert.runModal() == .alertFirstButtonReturn, panel.runModal() == .OK, let url = panel.url,
              (try? await LAContext().evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "恢复 Tiny 数据库密钥")) == true else {
            NSApp.terminate(nil)
            return
        }
        do {
            let withMFA = restoreSeeds.state == .on
            let password = field.stringValue
            field.stringValue = ""
            try await Task.detached {
                try Database.recover(at: Database.defaultPath, from: url, password: password, keyStore: .database, restoreMFA: withMFA)
            }.value
            startWithDatabase()
        } catch {
            let failure = NSAlert()
            failure.messageText = "恢复失败，请检查密码和数据库。若 MFA 账户列表有变化，可重试并取消勾选 MFA。"
            failure.runModal()
            NSApp.terminate(nil)
        }
    }

    @objc private func lockMFA(_ notification: Notification) { state?.mfaSession.lock() }

    func applicationWillTerminate(_ notification: Notification) {
        state?.monitor.clearCodeIfCurrent()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    // MARK: Menus

    /// Accessory apps have no visible menu bar, but text fields still need an Edit menu for Cmd+C/V/X/A/Z.
    /// Quit deliberately has no key equivalent: the panel implements hold-to-quit for Command+Q.
    private func buildMainMenu() {
        let main = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Tiny")
        appMenu.addItem(withTitle: "退出 Tiny", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "编辑")
        edit.addItem(withTitle: "撤销", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = NSMenuItem(title: "重做", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)

        NSApp.mainMenu = main
    }

    private func statusIcon() -> NSImage? {
        let url = Bundle.main.url(forResource: "tiny_logo", withExtension: "png")
            ?? URL(fileURLWithPath: #filePath)
                .deletingLastPathComponent()
                .appendingPathComponent("../../../Resources/tiny_logo.png").standardizedFileURL
        // Keep the upper-right white dog and its rounded black background together.
        let mark = CGRect(x: 1222, y: 51, width: 440, height: 440)
        guard let sheet = NSImage(contentsOf: url),
              let pixels = sheet.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let icon = pixels.cropping(to: mark) else {
            return NSImage(systemSymbolName: "doc.on.clipboard", accessibilityDescription: "Tiny")
        }
        let image = NSImage(cgImage: icon, size: NSSize(width: 20, height: 20))
        image.isTemplate = false
        image.accessibilityDescription = "Tiny"
        return image
    }

    @objc private func showAbout() {
        let alert = NSAlert()
        alert.messageText = "Tiny " + BuildInfo.current.version
        alert.informativeText = BuildInfo.current.stamp + "\n\n" + Bundle.main.bundleURL.path
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func buildStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = statusIcon()
        let menu = NSMenu()
        let info = BuildInfo.current
        item.button?.toolTip = info.label
        menu.addItem(NSMenuItem(title: UIStrings.text("关于 ", "About ") + info.label, action: #selector(showAbout), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "显示/隐藏", action: #selector(toggleWindow), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "退出", action: #selector(quit), keyEquivalent: ""))
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func toggleWindow() { WindowController.shared.toggle() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Hotkey

    private func registerHotkey() {
        let shortcut = state.settings.hotkey
        if !hotkey.start(shortcut: shortcut, action: { WindowController.shared.toggle() }) {
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = "全局热键注册失败"
            alert.informativeText = "无法注册全局热键，仍可通过菜单栏图标打开面板。\n\n快捷键：\(shortcut)\n\n请检查快捷键格式是否正确，或是否与其它应用冲突。"
            alert.runModal()
        }
    }

    private func observeHotkeyChanges() {
        hotkeyObserver = NotificationCenter.default.addObserver(forName: .devBoxHotkeyChanged, object: nil, queue: .main) { [weak self] note in
            guard let requested = note.object as? String else { return }
            MainActor.assumeIsolated { self?.applyHotkeyChange(requested) }
        }
    }

    private func applyHotkeyChange(_ requested: String) {
        if hotkey.restart(shortcut: requested, action: { WindowController.shared.toggle() }) {
            try? state.database.setSetting(AppSettings.keys.hotkey, requested)
            state.reloadSettings()
            state.showToast("全局热键已更新")
        } else {
            state.showToast("热键格式无效或已被占用")
        }
    }

    // MARK: Onboarding

    private func showOnboardingIfNeeded() {
        let key = AppSettings.keys.onboardingShown
        if let value = (try? state.database.setting(key)) ?? nil, value == "1" { return }
        let alert = NSAlert()
        alert.messageText = "欢迎使用 Tiny"
        alert.informativeText = """
        Tiny 是一个常驻菜单栏的剪贴板与开发者小工具，没有 Dock 图标。

        • 按 \(state.settings.hotkey) 随时唤出 / 收起面板
        • 列表里直接输入即可搜索，↑/↓ 选择，Enter 粘贴，Esc 收起面板
        • 右键条目可“以纯文本复制/粘贴”、JSON 美化/压缩、去除多余空白

        为正常使用自动粘贴，请在“系统设置 → 隐私与安全性”中授予“辅助功能”权限。
        本机数据库已启用整库加密，请在设置中备份数据库密钥。
        """
        alert.runModal()
        try? state.database.setSetting(key, "1")
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}

@main struct DevBoxMain {
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first == "--clean-ocr" {
            do {
                guard let path = ProcessInfo.processInfo.environment["CLIP_PANEL_DB_PATH"],
                      FileManager.default.fileExists(atPath: path) else { exit(2) }
                let database = try Database(path: URL(fileURLWithPath: path))
                print("Before", try database.verificationSummary())
                try database.maintainOCR()
                print("After", try database.verificationSummary())
                return
            } catch {
                print("OCR maintenance failed: \(type(of: error))")
                exit(1)
            }
        }
        if CommandLine.arguments.dropFirst().first == "--migrate-and-verify" {
            do {
                let database = try Database()
                let preflight = try database.mfaPreflight()
                print("MFA pending=\(preflight.pending) unsupported=\(preflight.unsupported)")
                let count = try database.migrateMFA()
                let usable = try database.verifyMFA()
                print(try database.verificationSummary(), "migrated=\(count) verified seeds, usable=\(usable)")
                return
            } catch let failure as KeyFailure {
                print("Migration failed: \(failure)")
                exit(1)
            } catch {
                print("Migration failed: \(String(describing: type(of: error)))")
                exit(1)
            }
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
