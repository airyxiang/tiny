import sys

from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu

from core.clipboard.manager import ClipboardManager
from core.mfa import MFAService
from ui.windows import ClipboardGUI


def update_mfa_codes(window):
    codes = MFAService.get_all_codes()
    window.mfa_list.clear()
    for code in codes:
        window.mfa_list.addItem(f"{code.name}: {code.code}")

    # window.title_bar.mfa_label.setText(" ".join(
    #     f"{item.name}: {item.code}" for item in
    #     MFAService.get_all_codes()) if MFAService.get_all_codes() else "".strip())


def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)

    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    window.setOpacity(0.9)

    timer = QTimer()
    timer.timeout.connect(lambda: update_mfa_codes(window))
    timer.start(60000)

    # 初始化显示
    update_mfa_codes(window)

    # 创建系统托盘图标
    tray = QSystemTrayIcon()
    tray.setIcon(QIcon.fromTheme("edit-copy"))  # 使用系统剪贴板图标

    # 创建托盘菜单
    menu = QMenu()
    show_action = menu.addAction("显示")
    show_action.triggered.connect(window.show)
    quit_action = menu.addAction("退出")
    quit_action.triggered.connect(app.quit)

    tray.setContextMenu(menu)
    tray.show()

    window.show()
    sys.exit(app.exec())


if __name__ == '__main__':
    main()
