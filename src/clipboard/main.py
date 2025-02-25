import sys
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu
from PyQt6.QtGui import QIcon
from src.clipboard.clipboard_manager import ClipboardManager
from ui.main_window import ClipboardGUI


def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)  # 防止最后一个窗口关闭时退出应用

    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    window.setOpacity(0.7)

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
