import sys

from PyQt6.QtCore import QTimer, Qt
from PyQt6.QtGui import QIcon
from PyQt6.QtWidgets import QApplication, QSystemTrayIcon, QMenu

from core.clipboard.manager import ClipboardManager
from ui.main_window import ClipboardGUI
from ui.toast import ToastNotification


#
#
# def update_mfa_codes(window):
#     codes = MFAService.get_all_codes()
#
#     # 清理旧的显示
#     for widget in window.mfa_displays.values():
#         widget.setParent(None)
#     window.mfa_displays.clear()
#
#     # 创建新的显示
#     mfa_layout = QGridLayout()
#     for i, code in enumerate(codes):
#         name_label = QLabel(code.name)
#         name_label.setStyleSheet("color: white;")
#
#         code_display = QLineEdit(code.code)
#         code_display.setReadOnly(True)
#         code_display.setStyleSheet("""
#             background: rgba(0, 0, 0, 100);
#             border: 1px solid #555;
#             border-radius: 5px;
#             padding: 5px;
#             color: #00ff00;
#             font-family: monospace;
#         """)
#         code_display.mouseDoubleClickEvent = lambda _, text=code.code: QApplication.clipboard().setText(text)
#
#         mfa_layout.addWidget(name_label, i, 0)
#         mfa_layout.addWidget(code_display, i, 1)
#
#         window.mfa_displays[code.name] = code_display
#
#     # 如果之前的布局存在，先清除
#     if window.mfa_list.layout():
#         QWidget().setLayout(window.mfa_list.layout())
#
#     window.mfa_list.setLayout(mfa_layout)
#

def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)

    clipboard_manager = ClipboardManager()
    window = ClipboardGUI(clipboard_manager)
    # window.setOpacity(1)
    window.toggle_window_top()

    # 获取剪贴板引用
    clipboard = QApplication.clipboard()

    # 上一次剪贴板内容，用于避免重复提示
    last_clipboard_content = clipboard.text()

    # 剪贴板变化处理函数
    def on_clipboard_change():
        # 更新剪贴板管理器
        clipboard_manager._on_clipboard_change()

        # 如果计算器窗口存在，更新计算器显示
        if hasattr(window, 'calculator_widget'):
            window.calculator_widget.update_from_clipboard()

        # 显示提示窗口
        current_content = clipboard.text()
        nonlocal last_clipboard_content

        # 如果内容有变化且不为空，显示提示
        if current_content and current_content != last_clipboard_content:
            last_clipboard_content = current_content
            # 创建并显示提示窗口
            # toast = ToastNotification("复制成功", None)
            # toast.show_toast()
            window.show_copy_success_toast()

    # 连接剪贴板变化信号
    clipboard.dataChanged.connect(on_clipboard_change)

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
    show_action = menu.addAction("显示")
    show_action.triggered.connect(window.show_and_activate)  # 使用show_and_activate而不是show
    quit_action = menu.addAction("退出")
    quit_action.triggered.connect(app.quit)

    tray.setContextMenu(menu)
    tray.show()

    window.show()
    sys.exit(app.exec())


if __name__ == '__main__':
    main()
