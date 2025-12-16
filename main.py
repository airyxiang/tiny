import logging
import sys

from PyQt6.QtCore import QTimer, Qt
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu, QMessageBox

from configuration.hotkey import SHOW
from core.clipboard.manager import ClipboardManager
from core.hotkey import GlobalHotkey
from ui.main_window import ClipboardGUI

def main():
    logging.basicConfig(level=logging.WARNING)

    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)

    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    # window.setOpacity(1)
    window.toggle_window_top()

    # 确保即使窗口隐藏也能继续监听剪贴板
    window.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
    window.setAttribute(Qt.WidgetAttribute.WA_MacAlwaysShowToolWindow, True)

    # 设置定时器更新 MFA 代码
    timer = QTimer()
    timer.timeout.connect(window.update_mfa_codes)
    timer.start(60000)  # 每分钟更新一次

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
    global_hotkey = GlobalHotkey(SHOW, window)
    global_hotkey.triggered.connect(window.toggle_visibility)
    result = global_hotkey.register()
    if not result.success:
        logging.error("Failed to register global hotkey %s: %s", SHOW, result.error)
        normalized = result.normalized_shortcut or "<unknown>"
        QMessageBox.warning(
            window,
            "Hotkey registration failed",
            "Global hotkey could not be registered.\n\n"
            f"Shortcut: {SHOW}\n"
            f"Normalized: {normalized}\n"
            f"Error: {result.error}\n\n"
            "On macOS, grant permissions in:\n"
            "System Settings → Privacy & Security → Accessibility\n"
            "and possibly Input Monitoring.",
        )

    app.aboutToQuit.connect(global_hotkey.unregister)

    window.show()
    sys.exit(app.exec())


if __name__ == '__main__':
    main()
