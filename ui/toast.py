from PyQt6.QtCore import Qt, QTimer, QPoint, QEventLoop
from PyQt6.QtWidgets import QLabel, QWidget, QVBoxLayout, QApplication
from PyQt6.QtGui import QColor


class ToastNotification(QWidget):
    """
    一个简单的提示窗口，显示在屏幕底部，短暂显示后自动消失
    """
    def __init__(self, message, parent=None, duration=1000):
        super().__init__(parent)
        self.duration = duration
        
        # 设置窗口属性 - 使用更强的窗口标志
        self.setWindowFlags(
            Qt.WindowType.FramelessWindowHint |
            Qt.WindowType.WindowStaysOnTopHint |
            Qt.WindowType.Tool |
            Qt.WindowType.NoDropShadowWindowHint
        )
        self.setAttribute(Qt.WidgetAttribute.WA_TranslucentBackground)
        self.setAttribute(Qt.WidgetAttribute.WA_ShowWithoutActivating)
        self.setAttribute(Qt.WidgetAttribute.WA_AlwaysStackOnTop)
        
        # 创建布局
        layout = QVBoxLayout(self)
        layout.setContentsMargins(15, 10, 15, 10)
        
        # 创建标签
        self.label = QLabel(message)
        self.label.setStyleSheet("""
            color: white;
            font-size: 14px;
            padding: 8px;
        """)
        self.label.setAlignment(Qt.AlignmentFlag.AlignCenter)
        layout.addWidget(self.label)
        
        # 设置样式
        self.setStyleSheet("""
            background-color: rgba(40, 40, 40, 0.8);
            border-radius: 10px;
        """)
        
        # 设置定时器自动关闭
        self.timer = QTimer(self)
        self.timer.timeout.connect(self.close)
        self.timer.setSingleShot(True)
        
    def show_toast(self):
        """显示提示并设置位置"""
        # 获取屏幕尺寸
        screen = QApplication.primaryScreen().geometry()
        
        # 计算窗口位置 (底部中央)
        self.adjustSize()
        position = QPoint(
            screen.width() // 2 - self.width() // 2,
            screen.height() - self.height() - 100  # 距离底部100像素
        )
        self.move(position)
        
        # 显示窗口
        self.show()
        self.raise_()  # 确保窗口在最前面
        
        # 使用事件循环来阻塞，确保窗口显示指定时间
        loop = QEventLoop()
        QTimer.singleShot(self.duration, loop.quit)
        loop.exec()
        
        # 关闭窗口
        self.close()