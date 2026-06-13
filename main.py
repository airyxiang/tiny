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
    stored_max_items = db.get_setting("max_items")
    max_items = int(stored_max_items) if stored_max_items else 100

    stored_hotkey = db.get_setting("show_hotkey")
    show_hotkey = stored_hotkey or SHOW

    clipboard_manager = ClipboardManager(max_items=max_items)
    window = ClipboardGUI(clipboard_manager)
    # window.setOpacity(1)
    window.toggle_window_top()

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
        normalized = result.normalized_shortcut or "<unknown>"
        QMessageBox.warning(
            window,
            "Hotkey registration failed",
            "Global hotkey could not be registered.\n\n"
            f"Shortcut: {show_hotkey}\n"
            f"Normalized: {normalized}\n"
            f"Error: {result.error}\n\n"
            "On macOS, grant permissions in:\n"
            "System Settings → Privacy & Security → Accessibility\n"
            "and possibly Input Monitoring.",
        )

    window.global_hotkey = global_hotkey
    app.aboutToQuit.connect(window.unregister_global_hotkey)

    hotkey_watchdog = QTimer(window)
    hotkey_watchdog.setInterval(30_000)
    hotkey_watchdog.timeout.connect(
        lambda: _ensure_global_hotkey_is_alive(global_hotkey, show_hotkey)
    )
    hotkey_watchdog.start()

    window.show()
    try:
        sys.exit(app.exec())
    finally:
        if fault_file is not None:
            fault_file.close()


if __name__ == '__main__':
    main()
