import logging
import sys

from PyQt6.QtCore import QTimer, Qt
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu, QMessageBox

from configuration.hotkey import SHOW
from core.clipboard.manager import ClipboardManager
from core.database.db import DB
from core.hotkey import GlobalHotkey
from core.logging_utils import (
    configure_logging,
    get_app_paths,
    install_crash_handlers,
    install_qt_message_handler,
)
from core.services.container import build_service_container
from core.services.settings import SettingsService
from ui.main_window import ClipboardGUI
from ui.panel_setup_macos import (
    install_dialog_raiser,
    set_accessory_activation_policy,
)


def _ensure_global_hotkey_is_alive(
    global_hotkey: GlobalHotkey,
    shortcut: str,
) -> None:
    if global_hotkey.is_listening():
        return

    result = global_hotkey.ensure_registered()
    if not result.success:
        logging.warning(
            "Global hotkey listener is not running; re-register failed: %s (%s)",
            shortcut,
            result.error,
        )


def _maybe_show_onboarding(
    settings: SettingsService,
    window,
    show_hotkey: str,
) -> None:
    """Show a localized, one-time welcome / permissions guide on first launch."""
    try:
        if settings.onboarding_shown:
            return
    except Exception:
        logging.exception("Failed to read onboarding flag; skipping guide")
        return

    QMessageBox.information(
        window,
        "欢迎使用 DevBox",
        "DevBox 是一个常驻菜单栏的剪贴板与开发者小工具，没有 Dock 图标。\n\n"
        f"• 按 {show_hotkey} 随时唤出 / 收起面板\n"
        "• 列表里按 1–9 数字键可快速选用对应条目，Esc 收起面板\n"
        "• 右键条目可“以纯文本复制/粘贴”、JSON 美化/压缩、去除多余空白\n\n"
        "为正常使用全局热键与自动粘贴，请在“系统设置 → 隐私与安全性”中授予：\n"
        "辅助功能、输入监控（用于热键与模拟粘贴）。\n"
        "剪贴板内容仅保存在本机，敏感内容会自动本地加密。",
    )

    try:
        settings.mark_onboarding_shown()
    except Exception:
        logging.exception("Failed to persist onboarding flag")


def main():
    paths = get_app_paths()
    configure_logging(paths.log_path)
    install_qt_message_handler()
    fault_file = install_crash_handlers(paths.fault_log_path)

    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)
    # Must run before app.exec(): turns this process into a panel-style
    # accessory app (no Dock icon, no menu bar, does not activate on launch).
    set_accessory_activation_policy()
    # Keep dialogs (diff, settings, message boxes) above the floating panel,
    # which lives at the status-window level.
    install_dialog_raiser(app)

    db = DB()
    services = build_service_container(db)
    stored_hotkey = services.settings.show_hotkey
    show_hotkey = stored_hotkey or SHOW

    clipboard_manager = ClipboardManager(services=services)
    window = ClipboardGUI(clipboard_manager, services.mfa)
    # window.setOpacity(1)
    # Pin state is restored from settings and applied in showEvent (see
    # _apply_pin_level); no need to force always-on-top at startup.

    # 确保即使窗口隐藏也能继续监听剪贴板
    window.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
    window.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

    # 设置定时器按 30 秒窗口刷新 MFA 代码
    timer = QTimer()
    timer.timeout.connect(window.update_mfa_codes_if_needed)
    timer.start(1000)

    # 初始化显示
    window.update_mfa_codes()

    # 创建系统托盘图标
    tray = QSystemTrayIcon()
    tray.setIcon(QIcon.fromTheme("edit-copy"))  # 使用系统剪贴板图标

    # 创建托盘菜单
    menu = QMenu()
    toggle_action = menu.addAction("显示/隐藏")
    toggle_action.triggered.connect(window.toggle_visibility)
    quit_action = menu.addAction("退出")
    quit_action.triggered.connect(app.quit)

    tray.setContextMenu(menu)
    tray.show()

    # Register the global hotkey so the window can be summoned anywhere.
    global_hotkey = GlobalHotkey(show_hotkey, window)
    global_hotkey.triggered.connect(window.toggle_visibility)
    result = global_hotkey.register()
    if not result.success:
        logging.error(
            "Failed to register global hotkey %s: %s",
            show_hotkey,
            result.error,
        )
        normalized = result.normalized_shortcut or "未知"
        QMessageBox.warning(
            window,
            "全局热键注册失败",
            "无法注册全局热键，仍可通过菜单栏图标打开面板。\n\n"
            f"快捷键：{show_hotkey}\n"
            f"解析结果：{normalized}\n"
            f"错误信息：{result.error}\n\n"
            "在 macOS 上，请前往以下位置授予权限：\n"
            "系统设置 → 隐私与安全性 → 辅助功能，\n"
            "如仍无效，请同时开启“输入监控”。",
        )

    window.global_hotkey = global_hotkey
    app.aboutToQuit.connect(window.unregister_global_hotkey)
    app.aboutToQuit.connect(db.close)

    hotkey_watchdog = QTimer(window)
    hotkey_watchdog.setInterval(30_000)
    hotkey_watchdog.timeout.connect(
        lambda: _ensure_global_hotkey_is_alive(global_hotkey, show_hotkey)
    )
    hotkey_watchdog.start()

    _maybe_show_onboarding(services.settings, window, show_hotkey)

    window.show_and_activate()
    try:
        sys.exit(app.exec())
    finally:
        if fault_file is not None:
            fault_file.close()


if __name__ == '__main__':
    main()
