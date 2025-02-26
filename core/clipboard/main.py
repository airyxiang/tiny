import sys

from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu

from core.clipboard.manager import ClipboardManager
from core.mfa.service import MFAService
from ui.main import ClipboardGUI


def update_mfa_codes():
    secrets = MFAService.get_all_codes()
    if secrets:
        codes_text = ""
        for item in secrets:
            codes_text += f"{item.name}: {item.code}  "
        return codes_text


def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)  # 防止最后一个窗口关闭时退出应用

    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    window.setOpacity(0.7)

    timer = QTimer()
    timer.timeout.connect(update_mfa_codes)
    timer.start(1000)  # 每秒更新一次
    codes_text = update_mfa_codes()  # 立即更新一次
    window.title_bar.mfa_label.setText(codes_text.strip())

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
